// 主状态：页面、录音到纸飞机的流程、颁奖、和后端同步。对应 iOS 的 Diary.swift、ModelPage.swift、Social.swift。
// 只在主线程用。界面读这里的状态，不自己存业务数据。
package app.jiang

import android.Manifest
import android.app.Application
import android.content.Context
import android.content.IntentSender
import android.content.pm.PackageManager
import android.util.AtomicFile
import android.util.Log
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.jiang.core.Api
import app.jiang.core.Award
import app.jiang.core.BadgeCase
import app.jiang.core.BadgeSpec
import app.jiang.core.Catalog
import app.jiang.core.CatNames
import app.jiang.core.Demo
import app.jiang.core.Entry
import app.jiang.core.Gift
import app.jiang.core.Journal
import app.jiang.core.Letter
import app.jiang.core.LiveTranscriber
import app.jiang.core.ModelSettings
import app.jiang.core.Models
import app.jiang.core.Problem
import app.jiang.core.Record
import app.jiang.core.Ticket
import app.jiang.core.Wav
import app.jiang.core.Why
import app.jiang.core.strings
import app.jiang.core.text
import app.jiang.core.why
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

enum class Page { RECORD, STRANGERS, SHELF }
enum class Stage { IDLE, LISTENING, READING, SUMMARIZING, CARD, EDITING, FOLD, SENT }
enum class Target { NOTE, GIFT }
enum class Look(val label: String) { AUTO("跟随系统"), LIGHT("浅色"), DARK("深色") }
enum class Buzz { DOWN, LIGHT, NO }

sealed interface Panel {
  /** 弹在页面上的小窗，底下还看得见 */
  val veiled get() = true

  data object Settings : Panel { override val veiled get() = false }
  data object ModelKeys : Panel { override val veiled get() = false }
  data object Planes : Panel { override val veiled get() = false }
  data object Unpair : Panel
  data object Reset : Panel
  data object Rename : Panel
  data object Offline : Panel
  data object Arrived : Panel
  data object Give : Panel
  data class Near(val id: Int) : Panel { override val veiled get() = false }
  data class Prize(val award: Award, val fresh: Boolean) : Panel { override val veiled get() = false }
  data class Send(val award: Award) : Panel { override val veiled get() = false }
}

/** 正在写的颁奖 */
data class Draft(
  val friend: Entry, val choice: String = friend.choices.firstOrNull().orEmpty(), val custom: String = "",
  val words: String = "", val salt: Int = 0, val seen: List<String> = emptyList(), val icon: String? = null,
) {
  val title get() = choice.ifEmpty { custom.trim() }
  val spec: BadgeSpec by lazy {
    Catalog.shared.spec(
      title.ifEmpty { "奖" }, friend.tag, salt,
      icon ?: friend.icon.takeIf { salt == 0 && title == friend.name })
  }
  fun named(choice: String, custom: String = this.custom) =
    copy(choice = choice, custom = custom.take(10), salt = 0, icon = null, seen = emptyList())
}

/** 需要 Activity 才能做的事 */
interface Host {
  fun askMicrophone(done: (Boolean) -> Unit)
  fun askBluetooth(done: (Boolean) -> Unit)
  fun pickDevice(sender: IntentSender)
  fun share(award: Award)
  fun buzz(kind: Buzz)
}

class Diary(app: Application) : AndroidViewModel(app) {
  private val scope get() = viewModelScope
  private val prefs = app.getSharedPreferences("jiang", Context.MODE_PRIVATE)
  private val vault = Vault(app)
  private val file = AtomicFile(File(app.filesDir, "journal.json"))
  private val microphone = Microphone()
  private val direct = Models()
  private val api = BuildConfig.SERVER.takeIf { it.isNotEmpty() }?.let { Api(it) }
  val medal = MedalLink(app, viewModelScope)
  var host: Host? = null

  var book by mutableStateOf(load())
    private set
  private fun update(change: (Journal) -> Journal) {
    val new = change(book)
    if (new === book) return
    book = new
    save()
  }

  var page by mutableStateOf(Page.RECORD)
    private set
  var home by mutableStateOf(Page.RECORD)
    private set
  var panel by mutableStateOf<Panel?>(null)
    private set
  var stage by mutableStateOf(Stage.IDLE)
    private set
  private var online by mutableStateOf(false)
  var name by mutableStateOf("")
  var naming by mutableStateOf(false)
    private set
  var raw by mutableStateOf("")
    private set
  var edit by mutableStateOf("")
  var sample by mutableStateOf("")
    private set
  private var status by mutableStateOf(HOLD)
  var toast by mutableStateOf("")
    private set
  var mood by mutableStateOf("")
    private set
  var card by mutableStateOf<Record?>(null)
    private set
  /** 纸条停几秒再飞走 */
  var hold by mutableStateOf(4.0)
    private set
  var draft by mutableStateOf(Draft(Entry.blank))
  var busy by mutableStateOf(false)
    private set
  var arriving by mutableStateOf(false)
    private set
  var retrying by mutableStateOf(false)
    private set
  var happyEntry by mutableStateOf<Int?>(null)
    private set
  var voice by mutableStateOf<Target?>(null)
    private set
  /** 麦克风真的开了。按下后要等零点几秒 */
  var hearing by mutableStateOf(false)
    private set
  var level by mutableStateOf(0.0)
    private set
  var batch by mutableStateOf(listOf<Entry>())
    private set
  private var feed by mutableStateOf(listOf<Entry>())
  var models by mutableStateOf(readModels())
    private set
  var look by mutableStateOf(Look.entries.firstOrNull { it.name == prefs.getString("look", null) } ?: Look.AUTO)
    private set
  /** 演示：陌生人和飞回来的颁奖用准备好的内容，录音和标题照常是真的 */
  var demo by mutableStateOf(prefs.getBoolean("demo", false))
    private set
  /** 系统里关了动画 */
  var still by mutableStateOf(false)

  /** 最近一次写文件成功了没有。要放在 init 前面，不然会被重置 */
  private var persisted = false
  private val ticket = Ticket()
  private var live: LiveTranscriber? = null
  private var started = 0L
  private var prefix = ""
  private var counted = false
  private var back: Panel? = null
  /** App 在前台 */
  var active by mutableStateOf(false)
    private set
  private var skipped = setOf<Int>()
  private var generation = 0
  private var nextSync = 0L
  private var syncing: Job? = null
  private var reaction: Job? = null
  private var notice: Job? = null
  private var processing: Job? = null
  private var timer: Job? = null
  private var meter: Job? = null

  init {
    if (!demo) update { it.dropExamples() }
    update { it.refresh(today()) }
    save()  // 第一次打开就把随机到的猫记下来
    fill()
    medal.shelf = {
      val list = BadgeCase.shelf(book.badges)
      if (list.isEmpty()) null else MedalLink.Shelf(list.joinToString("\n") { it.spec.key }, list.size) { kind ->
        list.map { medalJpeg(it.spec, kind) }
      }
    }
    scope.launch { connect() }
    scope.launch {
      while (true) {
        tick()
        delay(1000)
      }
    }
  }
  private fun today() = LocalDate.now().toEpochDay()

  // MARK: 存取

  private fun load(): Journal {
    if (!file.baseFile.exists()) return Journal()
    return runCatching { Journal.of(JSONObject(String(file.readFully()))) }.getOrElse {
      // 读不懂的日记先留一份，再新建
      file.baseFile.copyTo(File(file.baseFile.parentFile, "unreadable-${System.currentTimeMillis()}.json"))
      Journal()
    }
  }
  private fun save() {
    val out = runCatching { file.startWrite() }.getOrElse {
      persisted = false
      return notify(Why.OTHER.message)
    }
    try {
      out.write(book.json().toString().toByteArray())
      file.finishWrite(out)
      persisted = true
    } catch (_: java.io.IOException) {
      file.failWrite(out)
      persisted = false
      notify(Why.OTHER.message)
    }
  }

  // MARK: 提示和反应

  fun notify(text: String) {
    notice?.cancel()
    toast = text
    notice = scope.launch {
      delay(3600)
      toast = ""
    }
  }
  private fun react(m: String, ms: Long) {
    reaction?.cancel()
    mood = m
    reaction = scope.launch {
      delay(ms)
      mood = ""
    }
  }

  // MARK: 页面

  private fun show(p: Panel?) {
    panel = p
    if (p == null) fill()
  }
  /** 离开录音页前收尾：纸条直接寄出，不放动画 */
  private fun depart() {
    if (stage == Stage.CARD) post(false)
    cancelWork()
    if (stage != Stage.SENT) {
      stage = Stage.IDLE
      status = HOLD
    }
    card = null
    raw = ""
    edit = ""
    mood = ""
    reaction?.cancel()
  }
  private fun cancelWork() {
    ticket.next()
    processing?.cancel()
    timer?.cancel()
    meter?.cancel()
    live?.cancel()
    live = null
    microphone.discard()
    voice = null
    hearing = false
    busy = false
    arriving = false
    level = 0.0
  }
  fun navigate(p: Page) {
    if (p != page) {
      depart()
      page = p
    }
    if (p != Page.SHELF) home = p
    show(null)
  }
  fun present(p: Panel) {
    depart()
    if (p == Panel.Rename) name = book.name
    show(p)
  }
  /** 从一个面板走到另一个，不动录音 */
  fun swap(p: Panel) = show(p)
  fun dismiss() {
    when (panel) {
      Panel.Unpair, Panel.ModelKeys, Panel.Reset -> return show(Panel.Settings)
      Panel.Offline -> return show(back)
      else -> {}
    }
    cancelWork()
    show(null)
    draft = Draft(Entry.blank)
  }
  /** 系统返回键。返回 false 就交给系统，退出 App */
  val canGoBack get() = panel != null || page != Page.RECORD || stage == Stage.EDITING
  fun goBack() {
    when {
      panel is Panel.Send -> {}  // 正在送，几秒就好
      panel != null -> dismiss()
      stage == Stage.EDITING -> {
        edit = ""
        finishEdit()
      }
      page == Page.SHELF -> navigate(home)
      else -> navigate(Page.RECORD)
    }
  }
  fun appearance(l: Look) {
    look = l
    prefs.edit { putString("look", l.name) }
  }

  fun choose(cat: Int) = update { it.choose(cat) }
  fun nameCat() {
    if (naming) return
    val new = name.trim().take(8).ifEmpty { CatNames.of(book.seed) }
    if (panel == Panel.Rename) {
      update { it.copy(name = new) }
      name = ""
      return show(null)
    }
    naming = true
    timer = scope.launch {
      if (!still) delay(1150)
      naming = false
      name = ""
      update { it.copy(name = new) }
      nextSync = 0
      poll()
    }
  }
  /** 从头开始。模型的 Key 留着 */
  fun clear() {
    clearIdentity()
    cancelWork()
    notice?.cancel()
    reaction?.cancel()
    mood = ""
    toast = ""
    stage = Stage.IDLE
    status = HOLD
    name = ""
    raw = ""
    edit = ""
    card = null
    update { Journal() }
    scope.launch { medal.removeAll() }
    page = Page.RECORD
    home = Page.RECORD
    draft = Draft(Entry.blank)
    happyEntry = null
    show(null)
  }

  fun setActive(visible: Boolean) {
    active = visible
    medal.setForeground(visible)
    if (visible) {
      nextSync = 0
      tick()
      if (!online) scope.launch { connect() }
    } else {
      syncing?.cancel()
      release()
    }
  }
  private fun tick() {
    poll()
    val now = System.currentTimeMillis()
    if (demo) update { it.deliverExamples(now) }
    if (book.day != today()) {
      update { it.refresh(today()) }
      fill()
    }
    val first = book.planes.firstOrNull() ?: return
    if (!active || book.name.isEmpty() || panel != null || stage != Stage.IDLE && stage != Stage.SENT ||
      voice != null || arriving || first.award == null || first.told) return
    update { it.told() }
    show(Panel.Arrived)
  }

  // MARK: 模型

  private fun readModels() =
    vault.read("models")?.let { runCatching { ModelSettings.of(JSONObject(it)) }.getOrNull() } ?: ModelSettings()
  private suspend fun connect() {
    if (models.voice.ready && models.text.ready) {
      online = true
      return
    }
    val h = api?.let { try { it.health() } catch (_: Problem) { null } }
    online = (models.voice.ready || h?.voice == true) && (models.text.ready || h?.ready == true)
  }
  fun retry() {
    if (retrying) return
    retrying = true
    scope.launch {
      connect()
      retrying = false
      if (panel == Panel.Offline) if (online) show(back) else notify("还是连不上")
    }
  }
  /** 「存好并试一下」。result 依次报出语音和分析的结果 */
  suspend fun saveModels(new: ModelSettings, result: (voice: String?, text: String?) -> Unit) {
    try { vault.write("models", new.json().toString()) } catch (e: java.security.GeneralSecurityException) {
      Log.e("jiang", "vault: ${e.javaClass.simpleName}")
      return notify(Why.OTHER.message)
    }
    models = new
    connect()
    suspend fun outcome(work: suspend () -> Unit) = try {
      work()
      "能用"
    } catch (e: Problem) {
      when (e.why) {
        Why.KEY -> "Key 不对"
        Why.PATH -> "地址或模型名不对"
        else -> e.why.message
      }
    }
    if (!new.voice.ready) result("没填，用后端", null) else {
      result("正在试", null)
      val r = outcome { direct.testVoice(new.voice) }
      result(if (r == "能用" && new.voice.live) "能用，边说边出字" else r, null)
    }
    if (!new.text.ready) result(null, "没填，用后端") else {
      result(null, "正在试")
      result(null, outcome { direct.testText(new.text) })
    }
  }
  private fun server() = api ?: throw Problem(Why.OFF)
  private suspend fun hear(wav: ByteArray): String {
    live?.let { l ->
      try {
        Wav.check(wav)
        return l.finish()
      } catch (e: Problem) {
        if (e.why in listOf(Why.QUIET, Why.KEY, Why.PATH, Why.LONG)) throw e
        // 中途断了，用整段录音再来一次
      } finally {
        l.cancel()
        if (live === l) live = null
      }
    }
    return if (models.voice.ready) direct.transcribe(wav, models.voice) else server().transcribe(wav)
  }
  private suspend fun understand(text: String) =
    if (models.text.ready) direct.record(text, models.text) else server().record(text)
  private suspend fun tidy(text: String) =
    if (models.text.ready) direct.polish(text, models.text) else server().polish(text)
  private suspend fun pickIcon(name: String, text: String, avoid: List<String>) =
    if (models.text.ready) direct.icon(name, text, avoid, models.text) else server().icon(name, text, avoid)

  // MARK: 录音

  /** 说完了今天的句数 */
  val full get() = book.left == 0 && (stage == Stage.IDLE || stage == Stage.SENT)
  /** 话筒下面那行字。不显示剩余句数，说完了才提示 */
  val prompt get() = if (full && status == HOLD) DONE else status
  val canRecord get() = book.left > 0 && stage != Stage.READING && stage != Stage.SUMMARIZING && stage != Stage.EDITING

  /** 说满了还按话筒：要有回应，不能没反应 */
  fun pressWhenFull() {
    if (!full) return
    host?.buzz(Buzz.NO)
    react("nope", 850)
    notify(DONE)
  }
  fun press(target: Target) {
    if (voice != null || busy || target == Target.NOTE && !canRecord) return
    if (!online) {
      back = panel
      return show(Panel.Offline)
    }
    if (target == Target.NOTE) {
      depart()
      counted = false
    }
    val id = ticket.next()
    if (ContextCompat.checkSelfPermission(getApplication(), Manifest.permission.RECORD_AUDIO) !=
      PackageManager.PERMISSION_GRANTED) {
      host?.askMicrophone { ok ->
        if (ticket.valid(id)) if (ok) notify("可以说了，再按住一次") else noMic(target, "没有麦克风权限")
      }
      return
    }
    // 先给反应：下沉、震动、小猫歪头都在按下的那一刻。麦克风随后在后台开
    host?.buzz(Buzz.DOWN)
    voice = target
    started = System.nanoTime()
    sample = ""
    prefix = draft.words
    if (target == Target.NOTE) {
      status = ""
      stage = Stage.LISTENING
    }
    processing = scope.launch { listen(target, id) }
    meter = scope.launch {
      while (ticket.valid(id) && voice == target) {
        level = if (hearing) microphone.level else 0.0
        if (System.nanoTime() - started >= 60_000_000_000) return@launch release()
        delay(50)
      }
    }
  }
  private suspend fun listen(target: Target, id: Int) {
    val l = if (!models.voice.live) null else direct.live(models.voice) { text ->
      scope.launch {
        if (!ticket.valid(id) || voice != target) return@launch
        sample = text
        if (target == Target.GIFT) draft = draft.copy(words = (prefix + text).take(120))
      }
    }
    try {
      microphone.open(l?.let { it::feed })
    } catch (e: CancellationException) {
      l?.cancel()
      throw e
    } catch (_: Exception) {
      l?.cancel()
      if (!ticket.valid(id) || voice != target) return
      voice = null
      meter?.cancel()
      level = 0.0
      if (target == Target.NOTE) {
        stage = Stage.IDLE
        status = HOLD
      }
      return noMic(target, "这里用不了麦克风")
    }
    // 等的时候已经松手或走开
    if (!ticket.valid(id) || voice != target) {
      l?.cancel()
      return microphone.discard()
    }
    live = l
    hearing = true
    if (target == Target.NOTE) status = "在听"
  }
  private fun noMic(target: Target, message: String) {
    if (target == Target.NOTE) {
      edit = ""
      stage = Stage.EDITING
    }
    notify(message)
  }
  fun release() {
    val target = voice ?: return
    val heard = hearing
    voice = null
    hearing = false
    meter?.cancel()
    level = 0.0
    val id = ticket.next()
    if (!heard || System.nanoTime() - started < 350_000_000) {
      processing?.cancel()
      live?.cancel()
      live = null
      microphone.discard()
      host?.buzz(Buzz.NO)
      if (target == Target.NOTE) {
        stage = Stage.IDLE
        status = "再按久一点"
        react("nope", 850)
      } else {
        draft = draft.copy(words = prefix)
        notify("再按久一点")
      }
      return
    }
    host?.buzz(Buzz.LIGHT)  // 松手，听完了
    if (target == Target.GIFT) busy = true else {
      raw = sample  // 已经认出来的字留在纸上
      stage = Stage.READING
      status = ""
    }
    processing = scope.launch {
      try {
        val text = hear(microphone.finish())
        if (!ticket.valid(id)) return@launch
        if (target == Target.NOTE) return@launch summarize(text, id)
        draft = draft.copy(words = (prefix + text).take(120))
        val refined = tidy(text)
        if (ticket.valid(id) && refined.isNotBlank()) draft = draft.copy(words = (prefix + refined).take(120))
      } catch (e: CancellationException) {
        throw e
      } catch (e: Exception) {
        if (!ticket.valid(id)) return@launch
        val why = e.why()
        if (target == Target.NOTE) {
          if (why == Why.QUIET) {
            stage = Stage.IDLE
            status = why.message
          } else {
            edit = sample  // 断网也不丢已经认出来的字
            counted = false
            stage = Stage.EDITING
          }
          react("nope", 850)
        }
        if (why != Why.QUIET || target == Target.GIFT) notify(why.message)
      } finally {
        if (ticket.valid(id)) busy = false
      }
    }
  }

  // MARK: 一句话变成纸飞机

  private suspend fun summarize(text: String, id: Int) {
    stage = Stage.SUMMARIZING
    raw = text
    try {
      val r = understand(text)
      if (!ticket.valid(id)) return
      if (r.care) {
        raw = ""
        edit = ""
        card = null
        stage = Stage.IDLE
        status = "先找一个信任的人说说话吧"
        return
      }
      if (r.line.isNullOrEmpty()) throw Problem(Why.QUIET)
      update { it.refresh(today()) }
      if (!counted) {
        if (book.left == 0) {
          stage = Stage.IDLE
          return
        }
        update { it.copy(count = it.count + 1) }
        counted = true
      }
      card = r
      displayCard(4.0)
      host?.buzz(Buzz.LIGHT)
    } catch (e: CancellationException) {
      throw e
    } catch (e: Exception) {
      if (!ticket.valid(id)) return
      edit = text.take(800)
      stage = Stage.EDITING
      notify(e.why().message)
    }
  }
  private fun displayCard(seconds: Double) {
    stage = Stage.CARD
    status = "听到了"
    hold = seconds
    react("happy", 1500)
    timer?.cancel()
    timer = scope.launch {
      delay((seconds * 1000).toLong())
      if (stage == Stage.CARD) post(!still)
    }
  }
  private fun post(animated: Boolean) {
    val r = card ?: return
    update { it.post(r, raw, demo, System.currentTimeMillis()) }
    nextSync = 0
    poll()
    raw = ""
    edit = ""
    status = HOLD
    if (!animated) {
      stage = Stage.SENT
      return
    }
    stage = Stage.FOLD
    status = ""
    // 这里在 timer 自己里面，不能取消它，直接换成新的
    timer = scope.launch {
      delay(850)
      react("catch", 2200)
      host?.buzz(Buzz.LIGHT)
      delay(1750)
      arriving = true
      delay(250)
      arriving = false
      delay(100)
      if (stage == Stage.FOLD) {
        stage = Stage.SENT
        status = HOLD
      }
    }
  }
  fun beginEdit() {
    if (stage != Stage.CARD) return
    timer?.cancel()
    edit = raw
    stage = Stage.EDITING
  }
  fun finishEdit() {
    val value = edit.trim()
    if (value.isEmpty()) {
      stage = Stage.IDLE
      status = HOLD
      card = null
      raw = ""
      return
    }
    if (card != null && value == raw) return displayCard(1.8)
    val id = ticket.next()
    card = null
    processing = scope.launch { summarize(value, id) }
  }

  // MARK: 收奖

  fun approach(id: Int) { if (medal.state == MedalLink.State.NONE) collect(id) else show(Panel.Near(id)) }
  fun collect(id: Int) {
    val (new, award) = book.collect(id) ?: return
    update { new }
    medal.badgesChanged()
    show(Panel.Prize(award, true))
    nextSync = 0
    poll()
  }
  fun finishAward(a: Award, fresh: Boolean) {
    if (!fresh) return show(null)
    update { it.wear(a.id) }
    medal.badgesChanged()
    navigate(Page.SHELF)
    react("happy", 1700)
  }

  // MARK: 颁奖

  fun give(friend: Entry) {
    if (friend.id in book.given) return
    present(Panel.Give)
    draft = Draft(friend)
  }
  fun redraw() {
    val title = draft.title
    if (busy || voice != null || title.isEmpty()) return
    draft = draft.copy(seen = draft.seen + draft.spec.icon, salt = draft.salt + 1, icon = null)
    if (!online) return
    busy = true
    val id = ticket.next()
    processing = scope.launch {
      try {
        val icon = pickIcon(title, draft.words.trim(), draft.seen)
        if (ticket.valid(id) && draft.title == title) draft = draft.copy(icon = icon)
      } catch (e: Problem) {
        if (ticket.valid(id)) notify(e.why.message)
      }
      if (ticket.valid(id)) busy = false
    }
  }
  val canSend get() = !busy && voice == null && draft.words.isNotBlank() && draft.title.isNotEmpty()
  fun send() {
    if (panel != Panel.Give || !canSend) return
    val friend = draft.friend
    val a = Award(friend.id, friend.tag, draft.title, draft.spec, System.currentTimeMillis())
    val gift = Gift(a.name, draft.words.trim(), a.spec)
    val id = ticket.next()
    busy = true
    processing = scope.launch {
      try {
        if (friend.id > 0) server().award(friend.id, gift, identity().token ?: throw Problem(Why.NET))
        if (!ticket.valid(id)) return@launch
        busy = false
        update { it.give(a, friend.id, today()) }
        celebrate(a, friend)
      } catch (e: Problem) {
        if (!ticket.valid(id)) return@launch
        busy = false
        if (e.why == Why.TAKEN || e.why == Why.GONE) {
          feed = feed.filterNot { it.id == friend.id }
          dismiss()
          nextSync = 0
        }
        if (e.why == Why.WHO) forgetToken()
        notify(e.why.message)
      }
    }
  }
  private fun celebrate(a: Award, friend: Entry) {
    val sending = Panel.Send(a)
    show(sending)
    draft = draft.copy(words = "")
    timer = scope.launch {
      delay(if (still) 1800 else 4700)
      if (panel != sending) return@launch
      show(null)
      happyEntry = friend.id
      delay(1700)
      if (happyEntry == friend.id) happyEntry = null
    }
  }

  // MARK: 陌生人

  private val pool get() = (if (demo) Demo.strangers else feed).filter { it.id !in book.given }
  val hasMore by derivedStateOf { pool.any { f -> batch.none { it.id == f.id } } }
  /** 一次三句。别人先颁了的会换掉，自己刚颁的留着。弹层打开时不换 */
  fun fill(next: Boolean = false) {
    if (panel != null) return
    val all = pool
    var picks = if (next) emptyList() else batch.mapNotNull { old ->
      if (old.id in book.given) old else all.firstOrNull { it.id == old.id }
    }
    if (next) skipped = skipped + batch.map { it.id }
    var rest = all.filter { f -> f.id !in skipped && picks.none { it.id == f.id } }
    if (rest.isEmpty() && picks.isEmpty()) {
      skipped = emptySet()
      rest = all
    }
    picks = (picks + rest).take(3)
    batch = picks
  }
  /** 开着时不和后端交换，演示的纸条不会上传 */
  fun switchDemo(on: Boolean) {
    if (demo == on) return
    demo = on
    prefs.edit { putBoolean("demo", on) }
    syncing?.cancel()
    batch = emptyList()
    skipped = emptySet()
    if (!on) {
      update { it.dropExamples() }
      nextSync = 0
      poll()
    }
  }
  fun restoreDay() {
    update { it.restoreDay() }
    batch = emptyList()
    skipped = emptySet()
    notify("还原了")
  }

  // MARK: 和后端同步。令牌加密存放；断网时「从头开始」的旧令牌排队等着删

  private data class Identity(val token: String?, val leaving: List<String>)
  private fun identity(): Identity {
    val o = vault.read("identity")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject()
    return Identity(o.text("token"), o.optJSONArray("leaving")?.strings().orEmpty())
  }
  private fun keep(i: Identity) = vault.write(
    "identity", JSONObject().put("token", i.token).put("leaving", JSONArray(i.leaving)).toString())
  private fun forgetToken() {
    keep(identity().copy(token = null))
    update { it.lostAccount() }
    nextSync = 0
  }
  private fun clearIdentity() {
    generation++
    syncing?.cancel()
    val i = identity()
    if (i.token != null) keep(Identity(null, i.leaving + i.token))
    skipped = emptySet()
    feed = emptyList()
    batch = emptyList()
    nextSync = 0
  }
  private fun poll() {
    val server = api ?: return
    if (!active || demo || syncing?.isActive == true || System.currentTimeMillis() < nextSync) return
    val mine = generation
    syncing = scope.launch {
      try {
        exchange(server, mine)
        nextSync = System.currentTimeMillis() + 5000
      } catch (e: CancellationException) {
        throw e
      } catch (e: Exception) {
        if (mine != generation) return@launch
        if (e.why() == Why.WHO) forgetToken() else nextSync = System.currentTimeMillis() + 15_000
      }
    }
  }
  private suspend fun exchange(server: Api, mine: Int) {
    for (old in identity().leaving) {
      try { server.leave(old) } catch (e: Problem) { if (e.why != Why.WHO) throw e }
      identity().let { keep(it.copy(leaving = it.leaving - old)) }
    }
    if (book.name.isEmpty()) return
    val token = identity().token ?: server.join(book.seed).also { keep(identity().copy(token = it)) }
    if (mine != generation) return
    for (p: Letter in book.planes) {
      if (p.remoteId != null || p.award != null || p.example) continue
      val id = server.publish(p, token)
      update { it.sent(p.key, id) }
    }
    for (id in book.toAck) {
      if (!persisted) throw Problem(Why.OTHER)  // 奖章还没存好，先别告诉后端收到了
      server.opened(id, token)
      update { it.copy(toAck = it.toAck - id) }
    }
    val s = server.sync(token)
    update { old -> old.merge(s).let { if (it == old) old else it } }
    feed = s.feed.filter { it.seed in 0..26 && Catalog.shared.choices(it.tag).isNotEmpty() }
    fill()
  }

  // MARK: 硬件和分享

  fun pair() {
    val h = host ?: return
    h.askBluetooth { ok ->
      if (!ok) return@askBluetooth notify("没有蓝牙权限")
      medal.add(h::pickDevice) { notify("没连上，靠近一点再试") }
    }
  }
  fun unpair() {
    scope.launch { medal.remove() }
    show(Panel.Settings)
  }
  fun changeMedal(work: suspend () -> Unit) {
    scope.launch {
      try { work() } catch (e: CancellationException) { throw e } catch (_: Exception) { notify("没改成，靠近一点再试") }
    }
  }
  fun export(a: Award) { host?.share(a) }

  override fun onCleared() = cancelWork()

  private companion object {
    const val HOLD = "按住说话"
    const val DONE = "今天说完了，明天再来"
  }
}
