// 标准答案和 iOS 的测试是同一份。不用手机：./gradlew testDebugUnitTest
package app.jiang

import app.jiang.core.*
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test

class CoreTest {
  private fun resource(name: String) = javaClass.classLoader!!.getResource(name)!!.readBytes()
  private fun answer(name: String) = JSONObject(String(resource(name)))
  private fun JSONArray.rows() = List(length()) { getJSONArray(it).doubles() }

  @Before fun catalog() {
    Catalog.shared = Catalog { File("src/main/assets/$it.json").readText() }
  }

  @Test fun ink() {
    val v = answer("vectors.json")
    for (q in v.getJSONArray("rnd").rows()) assertEquals(q[1], Pen.rnd(q[0]), 1e-6)
    for (q in v.getJSONArray("noise").rows()) assertEquals(q[2], Pen.noise(q[0], q[1]), 1e-6)
    val tints = v.getJSONArray("tint")
    for (i in 0 until tints.length()) tints.getJSONArray(i).let {
      assertEquals(it.getString(2), tint(it.getString(0), it.getDouble(1)))
    }
    for (q in v.getJSONArray("pen").objects()) {
      val o = q.getJSONObject("opt")
      val pen = Pen(
        o.getDouble("w"), o.getDouble("s"), o.getDouble("j"), o.getDouble("br"), o.getDouble("gap"), o.getDouble("k"))
      val got = pen.polygons(curveOf(q.getJSONArray("path")))
      val want = q.getJSONArray("polygons").let { a -> List(a.length()) { a.getJSONArray(it).rows() } }
      assertEquals(want.map { it.size }, got.map { it.size })
      for ((a, b) in got.zip(want)) for ((x, y) in a.zip(b)) assertTrue(hypot(x.x - y[0], x.y - y[1]) <= 0.2)
    }
  }

  @Test fun badges() {
    val c = Catalog.shared
    assertEquals(listOf(27, 8, 24, 89), listOf(c.cats.size, c.props.size, c.presets.size, c.icons.size))
    val v = answer("vectors.json")
    for (t in v.getJSONArray("spec").objects()) {
      assertEquals(
        BadgeSpec.of(t.getJSONObject("out")),
        c.spec(t.getString("name"), t.getString("tag"), t.getInt("salt"), t.text("icon")))
    }
    val cuts = v.getJSONObject("cuts")
    for (k in cuts.keys()) {
      val want = cuts.getJSONObject(k).getJSONArray("rimQuadsPerTone").doubles()
      for ((a, b) in c.cuts.getValue(k).rim.zip(want)) assertTrue(abs(a.size / 5 - b) <= 1)
    }
  }

  @Test fun flights() {
    val f = answer("flights.json")
    val deliver = Flight.deliver(Box(195 - 130 * 0.507, 364.0, 130.0, 145.6), 390.0)
    val pickup = Flight.pickup(Pt(195.0, 260.0), 390.0)
    assertFalse(pickup.badgeAt(0.0)!!.string)
    assertTrue(pickup.badgeAt(pickup.pickupTime!!)!!.string)
    val land = deliver.badgeAt(deliver.releaseTime + 0.55999)!!
    assertEquals(364 + 145.6 * 0.575, land.frame.y, 0.01)
    assertEquals(41.6, land.width, 0.01)
    for ((key, run) in mapOf(
      "takeoff" to Flight.takeoff(Pt(195.0, 250.0), 390.0), "deliver" to deliver, "pickup" to pickup)) {
      assertNull(run.planeAt(run.duration))
      val o = f.getJSONObject(key)
      for ((got, want) in listOf(run.plane to o.getJSONObject("plane"), run.badge to o.optJSONObject("badge"))) {
        val rows = want?.getJSONArray("frames")?.rows().orEmpty()
        assertEquals(key, rows.size, got.size)
        for ((x, z) in got.zip(rows)) {
          assertTrue(key, hypot(x.x - z[0], x.y - z[1]) <= 1.5)
          assertEquals(key, z[2], x.degrees, 2.0)
        }
      }
    }
  }

  @Test fun confetti() {
    for (a in answer("confetti_check.json").getJSONArray("check").objects()) {
      val p = Confetti.pieces[a.getInt("i")]
      assertEquals(a.getString("kind"), p.kind.name.lowercase())
      assertEquals(a.getString("color"), p.color)
      assertEquals(a.getDouble("size"), p.size, 1e-3)
      for (k in a.getJSONArray("at").let { r -> List(r.length()) { r.getJSONArray(it) } }) {
        val got = p.path[k.getInt(0)]
        if (k.length() != 4) assertNull(got) else {
          assertEquals(k.getDouble(1), got!!.x, 1e-3)
          assertEquals(k.getDouble(2), got.y, 1e-3)
          assertEquals(k.getDouble(3), got.age, 1e-3)
        }
      }
    }
  }

  @Test fun journal() {
    var j = Journal(seed = 0, day = 1)
    assertSame(j, j.post(Record(care = true), "原话", false, 0))
    j = j.post(Record("今天订正完了错题", "学习", "错题订正奖"), "原话", false, 0)
    val key = j.planes[0].key
    assertEquals(32, key.length)
    assertNull(j.collect(1))
    j = j.sent(key, 17).receive(key, Gift("专注深耕奖", "真好", Catalog.shared.spec("专注深耕奖", "学习")), 5)
    val (k, award) = j.collect(1)!!
    assertEquals("原话", award.raw)
    assertEquals(listOf(17), k.toAck)
    assertNull(k.collect(1))
    val given = k.give(award, 9, 1).wear(award.id)
    assertEquals(6, given.left)
    assertEquals(given, Journal.of(JSONObject(given.json().toString())))
    assertEquals(5, given.refresh(2).left)
    // 演示：8 秒后飞回来，颁奖词用 AI 写的那句
    val demo = Journal(day = 1).post(Record("今天跑了步", "运动", cite = "风都追不上你"), "跑了步", true, 0)
    assertNull(demo.deliverExamples(7999).planes[0].award)
    assertEquals("风都追不上你", demo.deliverExamples(8000).planes[0].award!!.cite)
  }

  @Test fun words() {
    for (p in listOf(Words.recordPrompt, Words.iconPrompt, Words.polishPrompt)) {
      assertFalse(Regex("\\{(tags|neutral|icons)\\}").containsMatchIn(p))
      assertFalse(p.startsWith(" ") || "\n " in p)
    }
    assertEquals("TA和其他人弹吉他", Words.neutral("他和其他人弹吉他"))
    assertEquals("", Words.checkRecord(JSONObject("""{"line":"今天。"}""")).line)
    assertEquals("今天跑了3.5公里，有点累但很开心", Words.title("今天跑了3.5公里，有点累但很开心。"))
    assertEquals(
      Endpoint("https://a.cn/v1", "k", "m"),
      Endpoint(" https://a.cn/v1/chat/completions/ ", " k ", "").cleaned { "m" })
    assertFalse(Endpoint("http://a.cn/v1", "k", "m").safe)
  }

  @Test fun live() {
    assertEquals(Dialect.OPENAI, Dialect.of("https://aliyuncs.com.evil.cn/v1"))
    assertEquals(
      "https://dashscope.aliyuncs.com/api-ws/v1/realtime?model=qwen3-asr-flash-realtime",
      Dialect.ALIYUN.url(Endpoint("https://dashscope.aliyuncs.com/compatible-mode/v1", "k", "qwen3-asr-flash-realtime")))
    val t = Transcript(Dialect.ALIYUN)
    fun take(s: String) = t.take(JSONObject(s))
    val head = "conversation.item.input_audio_transcription"
    take("""{"type":"$head.text","item_id":"a","text":"今天","stash":"天汽"}""")
    assertEquals("今天天汽", t.text)
    assertFalse(take("""{"type":"$head.completed","item_id":"a","transcript":"今天天气不错"}"""))
    assertTrue(take("""{"type":"session.finished"}"""))
    assertEquals("今天天气不错", t.text)
    // 分多少段送，升采样的结果都一样
    val pcm = ByteArray(32000) { (it * 7).toByte() }
    val whole = Upsampler().push(pcm)
    val up = Upsampler()
    assertArrayEquals(whole, up.push(pcm.copyOf(3202)) + up.push(pcm.copyOfRange(3202, pcm.size)))
    assertEquals(48000.0, whole.size.toDouble(), 6.0)
  }

  @Test fun medal() = runBlocking {
    val file = resource("sample.hca")
    assertEquals("473bda5e", BadgeCase.crc32(file))
    val frames = ArrayList<ByteArray>()
    var p = 12
    while (p < file.size) {
      val n = java.nio.ByteBuffer.wrap(file).order(java.nio.ByteOrder.LITTLE_ENDIAN).getInt(p + 2)
      frames += file.copyOfRange(p + 6, p + 6 + n)
      p += 6 + n
    }
    assertArrayEquals(file, BadgeCase.packed(frames))

    val good = FakeMedal()
    good.upload(file, 182)
    assertArrayEquals(file, good.stored)
    assertEquals(List(45) { 182 } + listOf(2, 182), good.packets.take(47))
    val bad = FakeMedal(failAfter = 20000)
    assertTrue(runCatching { bad.upload(file, 182) }.isFailure)
    assertEquals(0, bad.stored.size)
    assertEquals("ABORT", bad.log.last())
    assertEquals(listOf(0, 0, 0, 1, 1, 2), listOf(0.0, 3.9, 4.4, 4.5, 8.4, 8.5).map { CubePose.at(it, 3, false).index })
  }
}

/** 照固件的规则来：每收满 8192 字节报一次进度，包超长就报错 */
private class FakeMedal(val limit: Int = 182, val failAfter: Int = Int.MAX_VALUE) : MedalWire {
  var stored = ByteArray(0)
  val packets = ArrayList<Int>()
  val log = ArrayList<String>()
  private var incoming = ByteArray(0)
  private var total = 0
  private var crc = ""
  private var reported = 0

  override suspend fun send(text: String, timeout: Long): String {
    val w = text.split(" ")
    log += w[0]
    return when (w[0]) {
      "START_ANIM" -> {
        total = w[1].toInt()
        crc = w[2]
        "READY $limit"
      }
      "END" -> {
        if (incoming.size != total || BadgeCase.crc32(incoming) != crc) throw MedalTrouble("refused")
        stored = incoming
        "OK ANIM bytes=$total"
      }
      else -> "OK ABORT"
    }
  }
  override suspend fun write(data: ByteArray) {
    if (data.size > limit || incoming.size + data.size > total) throw MedalTrouble("refused")
    packets += data.size
    incoming += data
    if (incoming.size > failAfter) throw MedalTrouble("away")
    if (incoming.size - reported >= 8192 || incoming.size == total) reported = incoming.size
  }
  override fun resetProgress() { reported = 0 }
  override suspend fun waitProgress(bytes: Int, timeout: Long) {
    if (reported < bytes) throw MedalTrouble("slow")
  }
}
