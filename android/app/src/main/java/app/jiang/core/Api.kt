// 自己的后端。接口见 docs/API.md。
package app.jiang.core

import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

class Record(
  val line: String? = null, val tag: String? = null, val name: String? = null, val icon: String? = null,
  val care: Boolean = false,
  /** AI 按原话写的颁奖词。只给「演示」用，真的颁奖词由颁奖的人写 */
  val cite: String? = null,
)

enum class Why(val message: String) {
  KEY("服务没接好"), PATH("服务没接好"), OFF("服务没接好"), LONG("太长了，说短一点"),
  BUSY("有点忙，等一会儿再试"), NET("连不上"), SLOW("等太久了，再试一次"), BAD("AI 没答好，再试一次"),
  QUIET("没听清，再说一次"), TAKEN("已经有人颁过了"), GONE("这句话已经收回了"),
  WHO("出错了，再试一次"), DB("出错了，再试一次"), OTHER("出错了，再试一次"),
}
class Problem(val why: Why) : Exception(why.name)
fun Throwable.why(): Why = (this as? Problem)?.why ?: Why.OTHER

val json = "application/json; charset=utf-8".toMediaType()
/** 不跟随跳转，免得把 Key 带到别的地址 */
val http: OkHttpClient = OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
  .connectTimeout(15, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS)
  .callTimeout(60, TimeUnit.SECONDS).build()

/** 发请求，返回状态码和正文。取消协程就取消请求 */
suspend fun OkHttpClient.ask(request: Request): Pair<Int, String> = suspendCancellableCoroutine { k ->
  val call = newCall(request)
  k.invokeOnCancellation { call.cancel() }
  call.enqueue(object : Callback {
    override fun onFailure(call: Call, e: IOException) {
      if (k.isActive) k.resumeWithException(Problem(if (e is InterruptedIOException) Why.SLOW else Why.NET))
    }
    override fun onResponse(call: Call, response: Response) {
      val result = runCatching { response.use { it.code to it.body.string() } }
      if (!k.isActive) return
      result.fold({ k.resume(it) }, { k.resumeWithException(Problem(Why.NET)) })
    }
  })
}

class Api(base: String, private val client: OkHttpClient = http) {
  private val base = base.trimEnd('/')
  class Health(val ready: Boolean, val voice: Boolean)

  private suspend fun call(
    route: String, body: JSONObject? = null, wav: ByteArray? = null, token: String? = null, method: String? = null,
  ): JSONObject {
    val data = wav?.toRequestBody("audio/wav".toMediaType()) ?: body?.toString()?.toRequestBody(json)
    val request = Request.Builder().url("$base/api/$route").method(method ?: if (data == null) "GET" else "POST", data)
    if (token != null) request.header("Authorization", "Bearer $token")
    val (code, text) = client.ask(request.build())
    val reply = try { JSONObject(text) } catch (_: JSONException) { throw Problem(Why.BAD) }
    if (code !in 200..299) {
      throw Problem(Why.entries.firstOrNull { it.name.equals(reply.text("code"), ignoreCase = true) } ?: Why.OTHER)
    }
    return reply
  }
  /** 回来的字段不对也算 bad */
  private inline fun <T> read(work: () -> T): T = try { work() } catch (_: JSONException) { throw Problem(Why.BAD) }

  suspend fun health() = call("health").let { read { Health(it.getBoolean("ready"), it.getBoolean("voice")) } }
  suspend fun transcribe(wav: ByteArray): String {
    Wav.check(wav)
    return call("transcribe", wav = wav).text("text")?.trim().orEmpty().ifEmpty { throw Problem(Why.QUIET) }
  }
  suspend fun record(text: String): Record {
    val r = call("record", JSONObject().put("text", text))
    if (r.optBoolean("care")) return Record(care = true)
    if (r.text("line").isNullOrEmpty() || r.text("tag") == null) throw Problem(Why.BAD)
    return Record(r.text("line"), r.text("tag"), r.text("name"), r.text("icon"), false, r.text("cite"))
  }
  suspend fun polish(text: String) = call("polish", JSONObject().put("text", text)).let { read { it.getString("text") } }
  suspend fun icon(name: String, text: String, avoid: List<String>): String? =
    call("icon", JSONObject().put("name", name).put("text", text).put("avoid", JSONArray(avoid))).text("icon")

  suspend fun join(seed: Int): String =
    call("me", JSONObject().put("seed", seed)).text("token").orEmpty().ifEmpty { throw Problem(Why.BAD) }
  suspend fun leave(token: String) { call("me", token = token, method = "DELETE") }
  suspend fun publish(p: Letter, token: String): Int = call(
    "planes",
    JSONObject().put("key", p.key).put("line", p.line).put("raw", p.raw).put("tag", p.tag)
      .put("name", p.name ?: JSONObject.NULL).put("icon", p.icon ?: JSONObject.NULL), token = token,
  ).let { read { it.getInt("id") } }
  suspend fun sync(token: String) = call("sync", token = token).let { read { Snapshot.of(it) } }
  suspend fun award(id: Int, gift: Gift, token: String) { call("planes/$id/award", gift.json(), token = token) }
  suspend fun opened(id: Int, token: String) { call("planes/$id/open", JSONObject(), token = token) }
}

/** 录音：16 kHz、16 位、单声道 */
object Wav {
  const val RATE = 16000
  private const val HEAD = 44

  fun wrap(pcm: ByteArray): ByteArray {
    val d = java.nio.ByteBuffer.allocate(HEAD + pcm.size).order(java.nio.ByteOrder.LITTLE_ENDIAN)
    d.put("RIFF".toByteArray()).putInt(36 + pcm.size).put("WAVEfmt ".toByteArray()).putInt(16)
      .putShort(1).putShort(1).putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16)
      .put("data".toByteArray()).putInt(pcm.size).put(pcm)
    return d.array()
  }
  fun body(wav: ByteArray) = wav.copyOfRange(HEAD, wav.size)

  /** 太长，或者几乎没声音，就不送去识别。只用来查 wrap 出来的文件 */
  fun check(wav: ByteArray) {
    if (wav.size < HEAD) throw Problem(Why.BAD)
    if (wav.size - HEAD > 60 * RATE * 2 + 3200) throw Problem(Why.LONG)
    var i = HEAD
    while (i + 1 < wav.size) {
      val v = (wav[i].toInt() and 255) or (wav[i + 1].toInt() shl 8)
      if (kotlin.math.abs(v) >= 263) return
      i += 2
    }
    throw Problem(Why.QUIET)
  }
}
