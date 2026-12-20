// 边说边识别。OpenAI Realtime 的转写会话，以及阿里云百炼的同类接口：事件名基本一样，地址、设置和返回字段不同。
package app.jiang.core

import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

enum class Dialect {
  OPENAI, ALIYUN;

  /** OkHttp 用 https 地址也能开 WebSocket */
  fun url(ep: Endpoint): String? {
    val u = ep.base.toHttpUrlOrNull() ?: return null
    if (!ep.safe) return null
    return when (this) {
      OPENAI -> u.newBuilder().addPathSegment("realtime").addQueryParameter("intent", "transcription")
      ALIYUN -> u.newBuilder().encodedPath("/api-ws/v1/realtime").addQueryParameter("model", ep.model)
    }.build().toString()
  }
  fun opening(model: String): JSONObject {
    fun o() = JSONObject()
    return when (this) {
      OPENAI -> {
        val t = o().put("model", model)
        // 新模型只收 languages，旧的只收 language
        if (model.startsWith("gpt-live")) t.put("languages", JSONArray(listOf("zh"))) else t.put("language", "zh")
        val input = o().put("format", o().put("type", "audio/pcm").put("rate", 24000))
          .put("transcription", t).put("turn_detection", JSONObject.NULL)
        o().put("type", "session.update")
          .put("session", o().put("type", "transcription").put("audio", o().put("input", input)))
      }
      // 必须开自动断句：关掉以后，要等整句提交了才出字
      ALIYUN -> o().put("type", "session.update").put("event_id", UUID.randomUUID().toString()).put(
        "session",
        o().put("input_audio_format", "pcm").put("sample_rate", 16000)
          .put("input_audio_transcription", o().put("language", "zh"))
          .put("turn_detection", o().put("type", "server_vad").put("threshold", 0.0).put("silence_duration_ms", 800)))
    }
  }
  fun append(pcm: ByteArray): JSONObject = JSONObject().put("type", "input_audio_buffer.append")
    .put("event_id", UUID.randomUUID().toString()).put("audio", Base64.getEncoder().encodeToString(pcm))
  fun closing(): JSONObject = JSONObject()
    .put("type", if (this == OPENAI) "input_audio_buffer.commit" else "session.finish")
    .put("event_id", UUID.randomUUID().toString())

  companion object {
    fun of(base: String): Dialect {
      val host = base.toHttpUrlOrNull()?.host.orEmpty()
      return if (host == "aliyuncs.com" || host.endsWith(".aliyuncs.com")) ALIYUN else OPENAI
    }
  }
}

/** 把平台发来的事件拼成一段完整的话。阿里云会按停顿分成几句，按出现的先后接起来 */
class Transcript(private val dialect: Dialect) {
  private val parts = LinkedHashMap<String, String>()
  val text get() = parts.values.joinToString("").trim()

  /** 返回 true 表示全部识别完 */
  fun take(e: JSONObject): Boolean {
    val id = e.text("item_id").orEmpty()
    when (e.text("type")) {
      "conversation.item.input_audio_transcription.delta" -> parts[id] = parts[id].orEmpty() + e.text("delta").orEmpty()
      // text 已经确定，stash 还可能改
      "conversation.item.input_audio_transcription.text" -> parts[id] = e.text("text").orEmpty() + e.text("stash").orEmpty()
      "conversation.item.input_audio_transcription.completed" -> {
        parts[id] = e.text("transcript") ?: parts[id].orEmpty()
        return dialect == Dialect.OPENAI
      }
      "session.finished" -> return true
      "error", "conversation.item.input_audio_transcription.failed" -> throw Problem(reason(e.optJSONObject("error")))
    }
    return false
  }
  companion object {
    fun reason(e: JSONObject?): Why {
      fun low(k: String) = e?.text(k).orEmpty().lowercase()
      val code = low("code")
      return when {
        "api_key" in code || "apikey" in code || "authentication" in low("type") -> Why.KEY
        "quota" in code || "rate_limit" in code || "throttl" in code -> Why.BUSY
        "model" in code || low("param").endsWith("model") -> Why.PATH
        else -> Why.BAD
      }
    }
  }
}

/** 16 kHz 升到 24 kHz，每 2 个点变 3 个。OpenAI 只收 24 kHz */
class Upsampler {
  private var rest = ShortArray(0)
  fun push(pcm: ByteArray): ByteArray {
    val all = rest + ShortArray(pcm.size / 2) {
      ((pcm[it * 2].toInt() and 255) or (pcm[it * 2 + 1].toInt() shl 8)).toShort()
    }
    val out = ByteArrayOutputStream(all.size * 3)
    fun put(v: Int) {
      out.write(v and 255)
      out.write(v shr 8 and 255)
    }
    var i = 0
    while (i + 2 < all.size) {
      val a = all[i].toInt()
      val b = all[i + 1].toInt()
      val c = all[i + 2].toInt()
      put(a)
      put((a + 2 * b) / 3)
      put((2 * b + c) / 3)
      i += 2
    }
    rest = all.copyOfRange(i, all.size)
    return out.toByteArray()
  }
}

/** 一次录音对应一个。feed 可以在任何线程调用，连上之前的声音会排队，不会丢。onText 在后台线程 */
class LiveTranscriber(ep: Endpoint, client: OkHttpClient, onText: (String) -> Unit) {
  private val audio = Channel<ByteArray>(Channel.UNLIMITED)
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
  private val work: Deferred<String> = scope.async { run(ep, client, onText) }

  fun feed(pcm: ByteArray) { audio.trySend(pcm) }
  /** 说完了，等最后的结果 */
  suspend fun finish(): String {
    audio.close()
    try {
      return work.await()
    } finally {
      scope.cancel()
    }
  }
  fun cancel() {
    audio.close()
    scope.cancel()
  }

  private suspend fun run(ep: Endpoint, client: OkHttpClient, onText: (String) -> Unit): String {
    val dialect = Dialect.of(ep.base)
    val url = dialect.url(ep) ?: throw Problem(Why.PATH)
    val result = CompletableDeferred<String>()
    val transcript = Transcript(dialect)
    var shown = ""
    val live = client.newBuilder().callTimeout(0, TimeUnit.SECONDS).readTimeout(0, TimeUnit.SECONDS).build()
    val socket = live.newWebSocket(
      Request.Builder().url(url).header("Authorization", "Bearer " + ep.key).build(),
      object : WebSocketListener() {
        override fun onMessage(webSocket: WebSocket, text: String) {
          val event = try { JSONObject(text) } catch (_: JSONException) { return }
          try {
            val done = transcript.take(event)
            if (transcript.text != shown) {
              shown = transcript.text
              onText(shown)
            }
            if (done) {
              if (shown.isEmpty()) result.completeExceptionally(Problem(Why.QUIET)) else result.complete(shown)
            }
          } catch (e: Problem) {
            result.completeExceptionally(e)
          }
        }
        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
          result.completeExceptionally(Problem(Why.NET))
        }
        // 没连上时看握手的状态码
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
          result.completeExceptionally(
            Problem(
              when (response?.code) {
                401, 403 -> Why.KEY
                402, 429 -> Why.BUSY
                in 300..399, 400, 404, 422 -> Why.PATH
                else -> Why.NET
              }))
        }
      })
    try {
      socket.send(dialect.opening(ep.model).toString())
      val up = Upsampler()
      for (chunk in audio) {
        // 中途出错就不用再传了，马上报出来
        if (result.isCompleted) return result.await()
        val pcm = if (dialect == Dialect.OPENAI) up.push(chunk) else chunk
        if (pcm.isNotEmpty()) socket.send(dialect.append(pcm).toString())
      }
      socket.send(dialect.closing().toString())
      return withTimeoutOrNull(15_000) { result.await() } ?: throw Problem(Why.SLOW)
    } catch (e: CancellationException) {
      socket.cancel()
      throw e
    } finally {
      socket.close(1000, null)
    }
  }
}
