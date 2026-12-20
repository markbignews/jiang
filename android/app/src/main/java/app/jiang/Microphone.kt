// 录音：16 kHz、16 位、单声道。边录边交出声音，同时留一整段，断网时可以重来。录音不存文件。
package app.jiang

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import app.jiang.core.Problem
import app.jiang.core.Wav
import app.jiang.core.Why
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class Microphone {
  /** 一次录音。读声音的线程自己负责停止和释放，别的线程只改 running */
  private class Take(val recorder: AudioRecord, val feed: ((ByteArray) -> Unit)?) {
    val tape = ByteArrayOutputStream()
    @Volatile var level = 0.0
    @Volatile var running = true
    lateinit var reader: Thread
  }
  private var take: Take? = null

  /** 打开麦克风要零点几秒，所以不占主线程。调用前要先有录音权限 */
  @SuppressLint("MissingPermission")
  suspend fun open(feed: ((ByteArray) -> Unit)?) {
    var made: Take? = null
    try {
      withContext(Dispatchers.IO) {
        val size = max(
          AudioRecord.getMinBufferSize(Wav.RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT),
          Wav.RATE)
        val r = AudioRecord(
          MediaRecorder.AudioSource.VOICE_RECOGNITION, Wav.RATE, AudioFormat.CHANNEL_IN_MONO,
          AudioFormat.ENCODING_PCM_16BIT, size)
        if (r.state != AudioRecord.STATE_INITIALIZED) {
          r.release()
          throw Problem(Why.OTHER)
        }
        r.startRecording()
        if (r.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
          r.release()
          throw Problem(Why.OTHER)
        }
        made = Take(r, feed).also(::read)
      }
    } catch (e: Throwable) {
      // 打开的时候用户已经松手：马上关掉，不能一直占着麦克风
      made?.running = false
      throw e
    }
    take = made
  }

  private fun read(t: Take) {
    t.reader = thread(name = "jiang-microphone") {
      val chunk = ByteArray(Wav.RATE / 10 * 2)  // 0.1 秒
      while (t.running) {
        val n = t.recorder.read(chunk, 0, chunk.size)
        if (n <= 0) break
        var peak = 0
        for (i in 0 until n - 1 step 2) {
          peak = max(peak, abs((chunk[i].toInt() and 255) or (chunk[i + 1].toInt() shl 8)))
        }
        t.level = min(1.0, peak / 32768.0 * 3)
        t.tape.write(chunk, 0, n)
        t.feed?.invoke(chunk.copyOf(n))
      }
      runCatching { t.recorder.stop() }
      t.recorder.release()
    }
  }
  val level get() = take?.level ?: 0.0

  /** 说完了，拿整段录音。最多等最后 0.1 秒 */
  suspend fun finish(): ByteArray {
    val t = take ?: throw Problem(Why.QUIET)
    take = null
    t.running = false
    withContext(Dispatchers.IO) { t.reader.join(1000) }
    return Wav.wrap(t.tape.toByteArray())
  }
  fun discard() {
    take?.running = false
    take = null
  }
}
