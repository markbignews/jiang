package app.jiang

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.IntentSender
import android.graphics.Bitmap
import android.os.Bundle
import android.provider.Settings
import android.view.HapticFeedbackConstants
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.FileProvider
import app.jiang.core.Award
import app.jiang.ui.Root
import java.io.File

class MainActivity : ComponentActivity(), Host {
  private val diary by viewModels<Diary>()
  private var answer: ((Boolean) -> Unit)? = null
  private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
    answer?.invoke(ok)
    answer = null
  }
  private val picker = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
    if (r.resultCode == Activity.RESULT_OK) r.data?.let(diary.medal::picked)
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge()
    diary.host = this
    setContent {
      Root(diary) { dark ->
        // 状态栏的图标颜色跟着 App 里选的外观走，不跟系统
        val style = SystemBarStyle.auto(0, 0) { dark }
        enableEdgeToEdge(style, style)
      }
    }
  }
  override fun onStart() {
    super.onStart()
    diary.host = this
    diary.still = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    diary.setActive(true)
  }
  override fun onStop() {
    diary.setActive(false)
    super.onStop()
  }
  override fun onDestroy() {
    if (diary.host === this) diary.host = null
    super.onDestroy()
  }

  override fun askMicrophone(done: (Boolean) -> Unit) = ask(Manifest.permission.RECORD_AUDIO, done)
  override fun askBluetooth(done: (Boolean) -> Unit) = ask(Manifest.permission.BLUETOOTH_CONNECT, done)
  private fun ask(name: String, done: (Boolean) -> Unit) {
    answer = done
    permission.launch(name)  // 已经有权限会直接回 true
  }
  override fun pickDevice(sender: IntentSender) = picker.launch(IntentSenderRequest.Builder(sender).build())

  override fun buzz(kind: Buzz) {
    window.decorView.performHapticFeedback(
      when (kind) {
        Buzz.DOWN -> HapticFeedbackConstants.LONG_PRESS
        Buzz.LIGHT -> HapticFeedbackConstants.CONFIRM
        Buzz.NO -> HapticFeedbackConstants.REJECT
      })
  }

  override fun share(award: Award) {
    val file = File(cacheDir, "share").apply { mkdirs() }.resolve("jiang.png")
    val saved = runCatching {
      file.outputStream().use { awardPicture(this, award).compress(Bitmap.CompressFormat.PNG, 100, it) }
    }.getOrDefault(false)
    if (!saved) return diary.notify("出错了，再试一次")
    val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri)
      .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newRawUri(null, uri)  // 系统分享面板要靠它显示缩略图
    startActivity(Intent.createChooser(send, null))
  }
}
