// 实体奖牌：配对、重连、自动放奖章。协议见 docs/HARDWARE.md，顺序和数值与 iOS 的 MedalLink.swift 相同。
// 找设备用系统的选择框（CompanionDeviceManager），所以不用扫描和定位权限。
// 蓝牙回调都在主线程，这个类只在主线程用。
package app.jiang

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanFilter
import android.companion.AssociationRequest
import android.companion.BluetoothLeDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.IntentSender
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import androidx.core.content.edit
import app.jiang.core.BadgeCase
import app.jiang.core.Kind
import app.jiang.core.MedalTrouble
import app.jiang.core.MedalWire
import app.jiang.core.objects
import app.jiang.core.text
import app.jiang.core.upload
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject

@SuppressLint("MissingPermission")  // 没有权限时 allowed() 会拦住，不会走到连接
class MedalLink(private val context: Context, private val scope: CoroutineScope) : MedalWire {
  enum class State { NONE, LINKING, AWAY, ON }
  data class Device(val mac: String, val kind: Kind)
  data class Info(val model: String?, val rot: Int, val bl: Int, val sleep: Int, val bytes: Int)
  class Shelf(val key: String, val count: Int, val draw: suspend (Kind) -> List<ByteArray>)

  var state by mutableStateOf(State.NONE)
    private set
  var info by mutableStateOf<Info?>(null)
    private set
  var devices by mutableStateOf(listOf<Device>())
    private set
  var current by mutableStateOf<String?>(null)
    private set
  /** 「正在放奖章」 */
  var loading by mutableStateOf(false)
    private set
  var storedCount by mutableStateOf(0)
    private set
  val kind get() = devices.firstOrNull { it.mac == current }?.kind ?: Kind.HOLO
  /** 同一款有两块时加编号 */
  fun label(d: Device): String {
    val same = devices.filter { it.kind == d.kind }
    return if (same.size > 1) "${d.kind.label} ${same.indexOf(d) + 1}" else d.kind.label
  }
  /** 现在要放进去的奖章，没有就返回 null。画图较慢，真要传才画 */
  var shelf: () -> Shelf? = { null }

  private val prefs = context.getSharedPreferences("medal", Context.MODE_PRIVATE)
  private val manager = context.getSystemService(BluetoothManager::class.java)
  private val pairing = context.getSystemService(CompanionDeviceManager::class.java)
  private val main = Handler(Looper.getMainLooper())
  private var foreground = false
  private var gatt: BluetoothGatt? = null
  private var control: BluetoothGattCharacteristic? = null
  private var data: BluetoothGattCharacteristic? = null
  private var packet = 20
  private var buffer = ""
  private var got = 0
  private var expected = 0
  private var lost: MedalTrouble? = null
  private var failures = 0
  private var reply: CompletableDeferred<String>? = null
  private var wrote: CompletableDeferred<Unit>? = null
  private val talking = Mutex()
  private var later: Job? = null
  private var retry: Job? = null
  private var settling: Job? = null

  init {
    runCatching {
      devices = JSONArray(prefs.getString("devices", "[]")).objects()
        .map { Device(it.getString("mac"), Kind.of(it.text("model"))) }
    }
    val last = prefs.getString("current", null)
    current = devices.firstOrNull { it.mac == last }?.mac ?: devices.firstOrNull()?.mac
    if (current != null) state = State.AWAY
    ContextCompat.registerReceiver(
      context,
      object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
          if (current == null) return
          when (i.getIntExtra(BluetoothAdapter.EXTRA_STATE, 0)) {
            BluetoothAdapter.STATE_ON -> reconnect(300)
            BluetoothAdapter.STATE_OFF -> reconnect(2500)
          }
        }
      },
      IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED), ContextCompat.RECEIVER_EXPORTED)
  }
  private fun save() = prefs.edit {
    putString(
      "devices",
      JSONArray(devices.map { JSONObject().put("mac", it.mac).put("model", it.kind.model) }).toString())
    putString("current", current)
  }

  // MARK: 配对

  /** 弹出系统选择框。show 负责打开它，选完把结果交给 picked */
  fun add(show: (IntentSender) -> Unit, failed: () -> Unit) {
    val request = AssociationRequest.Builder()
    for (k in Kind.entries) {
      request.addDeviceFilter(
        BluetoothLeDeviceFilter.Builder()
          .setScanFilter(ScanFilter.Builder().setServiceUuid(ParcelUuid.fromString(k.product)).build()).build())
    }
    val callback = object : CompanionDeviceManager.Callback() {
      // 安卓 13 以后系统会调 onAssociationPending，它默认也会转到这里
      @Deprecated("Deprecated in Java")
      override fun onDeviceFound(intentSender: IntentSender) = show(intentSender)
      override fun onFailure(error: CharSequence?) = failed()
    }
    runCatching { pairing!!.associate(request.build(), callback, main) }.onFailure { failed() }
  }
  fun picked(result: Intent) {
    var mac: String? = null
    var kind: Kind? = null
    if (Build.VERSION.SDK_INT >= 33) {
      mac = IntentCompat.getParcelableExtra(
        result, CompanionDeviceManager.EXTRA_ASSOCIATION, android.companion.AssociationInfo::class.java,
      )?.deviceMacAddress?.toString()
    }
    @Suppress("DEPRECATION")
    val found = result.getParcelableExtra<android.os.Parcelable>(CompanionDeviceManager.EXTRA_DEVICE)
    if (found is android.bluetooth.le.ScanResult) {
      mac = mac ?: found.device.address
      val ids = found.scanRecord?.serviceUuids.orEmpty().map { it.uuid }
      kind = Kind.entries.firstOrNull { UUID.fromString(it.product) in ids }
    } else if (found is BluetoothDevice) {
      mac = mac ?: found.address
    }
    val id = mac?.uppercase() ?: return
    // 认不出是哪一款就先当全息版，连上后设备会自己报
    devices = devices.filterNot { it.mac == id } + Device(id, kind ?: Kind.HOLO)
    adopt(id)
  }

  /** 「取消配对」。系统里的授权一起收回 */
  suspend fun remove() {
    val id = current ?: return
    later?.cancel()
    while (loading) delay(50)
    // 新固件收到 CLEAR 会清掉奖章，回到配对画面；不在身边就算了
    if (state == State.ON && info?.model != null) quietly { send("CLEAR") }
    if (current != id) return
    detach()
    runCatching { @Suppress("DEPRECATION") pairing?.disassociate(id) }
    prefs.edit { remove("put.$id") }
    devices = devices.filterNot { it.mac == id }
    save()
    devices.firstOrNull()?.let { adopt(it.mac) }
  }
  /** 「从头开始」：全部取消 */
  suspend fun removeAll() { repeat(devices.size) { remove() } }

  /** 换一块用。马上断开现在这块，连选中的那块，连上后自动放奖章 */
  fun choose(mac: String) { if (mac != current) adopt(mac) }
  private fun adopt(mac: String) {
    detach()
    current = mac
    save()
    state = State.LINKING
    connect()
  }

  // MARK: 连接

  fun allowed() = ContextCompat.checkSelfPermission(context, android.Manifest.permission.BLUETOOTH_CONNECT) ==
    android.content.pm.PackageManager.PERMISSION_GRANTED

  fun setForeground(visible: Boolean) {
    if (foreground == visible) return
    foreground = visible
    if (!visible || current == null) return  // 退到后台不主动断开，回来再检查
    failures = 0
    if (state == State.ON) {
      // 看着连着，其实可能早断了：问一声，没回就会自动重连
      if (!loading) scope.launch { if (quietly { send("INFO") }) stock() }
    } else if (settling == null) {
      reconnect(0)
    }
  }
  private suspend fun quietly(work: suspend () -> Unit): Boolean = try {
    work()
    true
  } catch (e: CancellationException) { throw e } catch (_: Exception) { false }

  private fun connect() {
    val mac = current ?: return
    if (!foreground || gatt != null || !allowed() || manager?.adapter?.isEnabled != true) {
      if (state != State.NONE && gatt == null) state = State.AWAY
      return
    }
    val device = runCatching { manager.adapter.getRemoteDevice(mac) }.getOrNull() ?: return
    buffer = ""
    gatt = device.connectGatt(
      context, false, calls, BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, main)
    // 安卓的连接 30 秒才超时。10 秒没握完手就显示「不在身边」，从头再来
    settling?.cancel()
    settling = scope.launch {
      delay(10_000)
      settling = null
      if (state != State.ON) reconnect(1000)
    }
  }
  /** 「再连一次」 */
  fun retryNow() {
    if (current == null) return
    failures = 0
    reconnect(300)
    state = State.LINKING
  }
  private fun hangUp() {
    settling?.cancel()
    settling = null
    gatt?.let {
      it.disconnect()
      it.close()
    }
    gatt = null
    control = null
    data = null
    val e = MedalTrouble("away")
    lost = e  // 正在传的马上停，设备上旧的奖章还在
    reply?.completeExceptionally(e)
    wrote?.completeExceptionally(e)
  }
  /** 放下正在用的这块，不动系统里的配对 */
  private fun detach() {
    later?.cancel()
    retry?.cancel()
    hangUp()
    failures = 0
    storedCount = 0
    current = null
    info = null
    state = State.NONE
  }
  /** 唯一的重来入口：清掉旧连接，过一会儿从头连 */
  private fun reconnect(after: Long) {
    hangUp()
    if (current == null) return
    state = State.AWAY
    retry?.cancel()
    retry = scope.launch {
      delay(after)
      connect()
    }
  }

  private val calls = object : BluetoothGattCallback() {
    override fun onConnectionStateChange(g: BluetoothGatt, status: Int, new: Int) {
      if (g !== gatt) return
      if (new == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
        // 大包传得快。对方不同意也会回调，照样往下走
        if (!g.requestMtu(512)) g.discoverServices()
      } else if (new == BluetoothProfile.STATE_DISCONNECTED) {
        Log.i(TAG, "disconnected $status")
        reconnect(2500)
      }
    }
    override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) {
      if (g !== gatt || control != null) return
      if (status == BluetoothGatt.GATT_SUCCESS) packet = mtu - 3
      g.discoverServices()
    }
    override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
      if (g !== gatt) return
      val s = g.getService(SERVICE)
      val c = s?.getCharacteristic(CONTROL)
      data = s?.getCharacteristic(DATA)
      val d = c?.getDescriptor(NOTIFY)
      if (c == null || d == null || data == null || !g.setCharacteristicNotification(c, true)) return reconnect(1000)
      control = c
      val on = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
      if (Build.VERSION.SDK_INT >= 33) g.writeDescriptor(d, on) else {
        @Suppress("DEPRECATION")
        d.value = on
        @Suppress("DEPRECATION")
        g.writeDescriptor(d)
      }
    }
    override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
      if (g !== gatt) return
      // 订阅成功以后才能发 INFO
      if (status == BluetoothGatt.GATT_SUCCESS) scope.launch { greet(g) } else reconnect(1000)
    }
    override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
      if (g !== gatt) return
      if (status == BluetoothGatt.GATT_SUCCESS) wrote?.complete(Unit)
      else wrote?.completeExceptionally(MedalTrouble("write $status"))
    }
    override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
      if (g === gatt) received(value)
    }
    // 安卓 12 走这里。13 以上系统只调上面那个
    @Deprecated("Deprecated in Java")
    override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
      @Suppress("DEPRECATION")
      if (g === gatt && Build.VERSION.SDK_INT < 33) received(c.value)
    }
  }

  private suspend fun greet(g: BluetoothGatt) {
    try {
      val o = JSONObject(send("INFO"))
      if (g !== gatt) return
      val i = Info(o.text("model"), o.optInt("rot"), o.optInt("bl"), o.optInt("sleep_s", 60), o.optInt("bytes"))
      info = i
      val k = Kind.of(i.model)
      devices = devices.map { if (it.mac == current) it.copy(kind = k) else it }
      save()
      settling?.cancel()
      settling = null
      state = State.ON
      stock()
    } catch (e: CancellationException) {
      throw e
    } catch (e: Exception) {
      Log.e(TAG, "INFO failed: ${e.message}")
      if (g === gatt) reconnect(1000)
    }
  }

  /** 回复会拆片，按换行拼回来 */
  private fun received(d: ByteArray) {
    buffer += String(d, Charsets.ISO_8859_1)  // 协议只有 ASCII
    while ('\n' in buffer) {
      val line = buffer.substringBefore('\n').trim()
      buffer = buffer.substringAfter('\n')
      if (line.isEmpty()) continue
      if (line.startsWith("PROG")) {
        val f = line.split(" ")
        val bytes = f.getOrNull(1)?.toIntOrNull()
        if (f.size != 3 || f[2].toIntOrNull() != expected || bytes == null || bytes !in got..expected) {
          lost = MedalTrouble("refused")
        } else {
          got = bytes
        }
        continue
      }
      val r = reply
      reply = null
      if (r != null) r.complete(line) else if (line.startsWith("ERR")) lost = MedalTrouble("refused")  // 传到一半设备报错
    }
  }

  // MARK: 命令。一次只发一条，不带换行

  private suspend fun put(c: BluetoothGattCharacteristic, value: ByteArray, type: Int) {
    val g = gatt ?: throw MedalTrouble("away")
    val done = CompletableDeferred<Unit>()
    wrote = done
    fun go() = if (Build.VERSION.SDK_INT >= 33) {
      g.writeCharacteristic(c, value, type) == BluetoothStatusCodes.SUCCESS
    } else {
      @Suppress("DEPRECATION")
      c.value = value
      c.writeType = type
      @Suppress("DEPRECATION")
      g.writeCharacteristic(c)
    }
    var tries = 0
    while (!go()) {
      if (g !== gatt || ++tries > 200) throw MedalTrouble("busy")
      delay(5)
    }
    // 不用 withTimeout：它抛的是取消，会被当成用户走开，不再重试
    withTimeoutOrNull(15_000) { done.await() } ?: throw MedalTrouble("slow")
  }

  override suspend fun send(text: String, timeout: Long): String = talking.withLock {
    val c = control ?: throw MedalTrouble("away")
    val r = CompletableDeferred<String>()
    reply = r
    val line = try {
      withTimeout(timeout) {
        put(c, text.toByteArray(), BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)
        r.await()
      }
    } catch (_: TimeoutCancellationException) {
      Log.e(TAG, "timed out: $text")
      // 晚到的回复会错配给下一条命令，所以断开，干净地重连
      if (control === c) reconnect(1000)
      throw MedalTrouble("slow")
    } finally {
      if (reply === r) reply = null
    }
    if (line.startsWith("ERR")) throw MedalTrouble("refused")
    line
  }

  /** 设备回「OK BL 70」，以它回的数为准。设备自己会记住，App 不用存 */
  private suspend fun set(name: String, value: Int): Int {
    while (loading) delay(50)
    if (state != State.ON) throw MedalTrouble("away")
    val f = send("CFG $name $value").split(" ")
    return if (f[0] == "OK" && f.getOrNull(1) == name) f.getOrNull(2)?.toIntOrNull() ?: throw MedalTrouble("refused")
    else throw MedalTrouble("refused")
  }
  /** 暗 30、正常 70、亮 100 */
  suspend fun brightness(percent: Int) { set("BL", percent).let { info = info?.copy(bl = it) } }
  /** 1 分钟 60、5 分钟 300、常亮 0 */
  suspend fun sleepAfter(seconds: Int) { set("SLEEP", seconds).let { info = info?.copy(sleep = it) } }
  /** 「转一下」。新固件只转四个方向；旧固件不报 model，八种轮着来 */
  suspend fun turn() {
    val i = info ?: throw MedalTrouble("away")
    val next = if (i.model == null) (i.rot + 5) % 8 else (i.rot and 4) or ((i.rot + 1) and 3)
    set("ROT", next).let { info = info?.copy(rot = it) }
  }

  // MARK: 放奖章

  /** 收到新奖章、戴上后调。等 3 秒再传，免得和得奖动画抢 */
  fun badgesChanged() {
    failures = 0
    later?.cancel()
    later = scope.launch {
      delay(3000)
      stock()
    }
  }
  private fun stock() {
    val g = gatt
    val id = current
    val s = shelf()
    if (!foreground || loading || failures >= 3 || state != State.ON || g == null || id == null || s == null) return
    val k = kind
    val key = k.model + "\n" + s.key  // 两种设备底色不同，换了要重传
    val old = prefs.getString("put.$id", null)
    if (old == "${info?.bytes}\n$key") {  // 每块各记各的，来回换不用重传
      storedCount = s.count
      return
    }
    loading = true
    scope.launch {
      var ok = false
      try {
        val file = BadgeCase.packed(s.draw(k))
        expected = file.size
        g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH)
        upload(file, packet)
        if (g !== gatt || state != State.ON) throw MedalTrouble("away")
        storedCount = s.count
        info = info?.copy(bytes = file.size)
        prefs.edit { putString("put.$id", "${file.size}\n$key") }
        ok = true
        failures = 0
      } catch (e: CancellationException) {
        throw e
      } catch (e: Exception) {
        // 不提示：旧的还在。重新连上会再传，连着失败 3 次就先停
        if (current == id) failures++  // 换了一块不算失败
        Log.e(TAG, "upload failed: ${e.message}")
      } finally {
        loading = false
      }
      if (g === gatt) g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_BALANCED)
      // 传的时候又有新奖章，或者换了一块，或者断了又连上
      if (ok || g !== gatt) stock() else if (state == State.ON) reconnect(1000)
    }
  }

  override fun resetProgress() {
    got = 0
    lost = null
  }
  override suspend fun write(data: ByteArray) {
    lost?.let { throw it }
    put(this.data ?: throw MedalTrouble("away"), data, BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE)
  }
  override suspend fun waitProgress(bytes: Int, timeout: Long) {
    val end = System.nanoTime() + timeout * 1_000_000
    while (got < bytes) {
      lost?.let { throw it }
      if (System.nanoTime() > end) throw MedalTrouble("slow")
      delay(4)
    }
  }

  private companion object {
    const val TAG = "medal"
    fun id(n: Int): UUID = UUID.fromString("7A10000$n-6B36-4D47-A531-6CF3E591A100")
    val SERVICE = id(1)
    val CONTROL = id(2)
    val DATA = id(3)
    val NOTIFY: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")
  }
}
