// 存在手机里的日记。整份是不可变的，每次改动都得到新的一份。
package app.jiang.core

import java.time.LocalDate
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

data class Gift(val name: String, val cite: String, val spec: BadgeSpec) {
  fun json(): JSONObject = JSONObject().put("name", name).put("cite", cite).put("spec", spec.json())
  companion object {
    fun of(o: JSONObject) = Gift(o.getString("name"), o.getString("cite"), BadgeSpec.of(o.getJSONObject("spec")))
  }
}

data class Award(
  val id: Int, val tag: String, val name: String, val spec: BadgeSpec, val at: Long,
  val worn: Boolean = false, val raw: String? = null, val line: String? = null,
  val cite: String? = null, val key: String? = null, val remoteId: Int? = null,
) {
  fun json(): JSONObject = JSONObject().put("id", id).put("tag", tag).put("name", name)
    .put("spec", spec.json()).put("at", at).put("worn", worn).put("raw", raw).put("line", line)
    .put("cite", cite).put("key", key).put("remoteID", remoteId)
  companion object {
    fun of(o: JSONObject) = Award(
      o.getInt("id"), o.getString("tag"), o.getString("name"), BadgeSpec.of(o.getJSONObject("spec")),
      o.getLong("at"), o.optBoolean("worn"), o.text("raw"), o.text("line"), o.text("cite"),
      o.text("key"), o.number("remoteID"))
  }
}

/** 陌生人的一句话。id 小于 0 是演示用的 */
data class Entry(
  val id: Int, val seed: Int, val line: String, val raw: String, val tag: String,
  val name: String? = null, val icon: String? = null,
) {
  val choices get() = (listOfNotNull(name) + Catalog.shared.choices(tag)).distinct().take(3)
  companion object {
    val blank = Entry(0, 1, "", "", "小事")
    fun of(o: JSONObject) = Entry(
      o.getInt("id"), o.getInt("seed"), o.getString("line"), o.getString("raw"), o.getString("tag"),
      o.text("name"), o.text("icon"))
  }
}

/** 一架纸飞机：自己说过、还没收下奖章的话 */
data class Letter(
  val id: Int, val key: String, val line: String, val raw: String, val tag: String, val name: String?,
  val icon: String?, val example: Boolean, val demoDue: Long? = null, val cite: String? = null,
  val remoteId: Int? = null, val award: Award? = null, val told: Boolean = false,
) {
  fun json(): JSONObject = JSONObject().put("id", id).put("key", key).put("line", line).put("raw", raw)
    .put("tag", tag).put("name", name).put("icon", icon).put("example", example).put("demoDue", demoDue)
    .put("cite", cite).put("remoteID", remoteId).put("award", award?.json()).put("told", told)
  companion object {
    fun of(o: JSONObject) = Letter(
      o.getInt("id"), o.getString("key"), o.getString("line"), o.getString("raw"), o.getString("tag"),
      o.text("name"), o.text("icon"), o.optBoolean("example"),
      if (o.isNull("demoDue")) null else o.getLong("demoDue"), o.text("cite"), o.number("remoteID"),
      o.optJSONObject("award")?.let(Award::of), o.optBoolean("told"))
  }
}

fun JSONObject.number(key: String): Int? = if (isNull(key)) null else getInt(key)

class Snapshot(val feed: List<Entry>, val planes: List<Item>) {
  class Item(
    val id: Int, val key: String, val line: String, val raw: String, val tag: String,
    val award: Gift?, val at: Long?,
  )
  companion object {
    fun of(o: JSONObject) = Snapshot(
      o.getJSONArray("feed").objects().map(Entry::of),
      o.getJSONArray("planes").objects().map {
        Item(
          it.getInt("id"), it.getString("key"), it.getString("line"), it.getString("raw"),
          it.getString("tag"), it.optJSONObject("award")?.let(Gift::of),
          if (it.isNull("at")) null else it.getDouble("at").toLong())
      })
  }
}

data class Journal(
  val seed: Int = CatNames.choices.random(), val day: Long = LocalDate.now().toEpochDay(),
  val count: Int = 0, val nextId: Int = 0, val name: String = "", val toAck: List<Int> = emptyList(),
  val planes: List<Letter> = emptyList(), val badges: List<Award> = emptyList(),
  val given: Map<Int, Award> = emptyMap(),
) {
  /** 每天 5 句，给一个人颁奖就多一句 */
  val left get() = maxOf(0, DAILY + given.size - count)

  /** 只在起名之前能换：起名后外观会告诉后端，陌生人看到的就是它 */
  fun choose(cat: Int) = if (name.isEmpty() && cat in CatNames.choices) copy(seed = cat) else this
  fun refresh(today: Long) = if (today == day) this else copy(day = today, count = 0, given = emptyMap())

  fun post(r: Record, raw: String, example: Boolean, now: Long): Journal {
    val line = r.line
    if (r.care || line.isNullOrEmpty() || raw.isEmpty()) return this
    val letter = Letter(
      nextId + 1, UUID.randomUUID().toString().replace("-", ""), line.take(44), raw, r.tag ?: "小事",
      r.name, r.icon, example, if (example) now + 8000 else null, if (example) r.cite else null)
    return copy(nextId = nextId + 1, planes = planes + letter)
  }
  /** 还原额度：今天又能说 5 句，也能再给演示里的陌生人颁奖 */
  fun restoreDay() = copy(count = 0, given = given.filterKeys { it > 0 })
  /** 演示关掉后，没收的演示纸飞机不会再有人颁奖，清掉 */
  fun dropExamples() = copy(planes = planes.filterNot { it.example })
  fun sent(key: String, id: Int) = copy(planes = planes.map { if (it.key == key) it.copy(remoteId = id) else it })
  fun lostAccount() = copy(
    toAck = emptyList(),
    planes = planes.map { it.copy(remoteId = null, award = it.award?.copy(remoteId = null)) })

  fun receive(key: String, gift: Gift, at: Long): Journal {
    if (!Catalog.shared.accepts(gift.spec) || planes.none { it.key == key && it.award == null }) return this
    return copy(
      planes = planes.map { p ->
        if (p.key != key) p else p.copy(
          award = Award(
            p.id, p.tag, gift.name, gift.spec, at, raw = p.raw, line = p.line, cite = gift.cite,
            key = p.key, remoteId = p.remoteId))
      }.sortedBy { it.award?.at ?: Long.MAX_VALUE })
  }
  fun merge(s: Snapshot): Journal = s.planes.fold(this) { j, item ->
    if (item.id in j.toAck || j.badges.any { it.key == item.key }) return@fold j
    var n = j
    if (n.planes.none { it.key == item.key }) {
      n = n.copy(
        nextId = n.nextId + 1,
        planes = n.planes + Letter(n.nextId + 1, item.key, item.line, item.raw, item.tag, null, null, false))
    }
    n = n.sent(item.key, item.id)
    if (item.award != null && item.at != null) n.receive(item.key, item.award, item.at) else n
  }
  /** 演示：到点的纸飞机飞回来。颁奖词由 AI 按原话写好，没写出来就空着，不拿固定的话顶替 */
  fun deliverExamples(now: Long): Journal =
    planes.filter { it.example && it.award == null && (it.demoDue ?: Long.MAX_VALUE) <= now }.fold(this) { j, p ->
      val title = p.name ?: Catalog.shared.choices(p.tag).firstOrNull() ?: "小事奖"
      j.receive(p.key, Gift(title, p.cite ?: "", Catalog.shared.spec(title, p.tag, icon = p.icon)), now)
    }
  /** 每架飞机只自动弹一次 */
  fun told() = copy(planes = planes.mapIndexed { i, p -> if (i == 0) p.copy(told = true) else p })
  fun collect(id: Int): Pair<Journal, Award>? {
    val a = planes.firstOrNull { it.id == id }?.award ?: return null
    return copy(
      planes = planes.filterNot { it.id == id }, badges = listOf(a) + badges,
      toAck = if (a.remoteId == null) toAck else toAck + a.remoteId) to a
  }
  fun wear(id: Int) = copy(badges = badges.map { if (it.id == id) it.copy(worn = true) else it })
  fun give(a: Award, entry: Int, today: Long): Journal = refresh(today).let {
    if (entry in it.given) it else it.copy(given = it.given + (entry to a))
  }

  fun json(): JSONObject = JSONObject().put("version", 2).put("seed", seed).put("day", day)
    .put("count", count).put("nextID", nextId).put("name", name).put("toAck", JSONArray(toAck))
    .put("planes", JSONArray(planes.map { it.json() })).put("badges", JSONArray(badges.map { it.json() }))
    .put("given", JSONObject().also { o -> given.forEach { (k, v) -> o.put(k.toString(), v.json()) } })

  companion object {
    const val DAILY = 5
    fun of(o: JSONObject): Journal {
      require(o.getInt("version") == 2 && o.getInt("seed") in 0..26)
      val ack = o.getJSONArray("toAck")
      val given = o.getJSONObject("given")
      return Journal(
        o.getInt("seed"), o.getLong("day"), o.getInt("count"), o.getInt("nextID"), o.getString("name"),
        List(ack.length()) { ack.getInt(it) }, o.getJSONArray("planes").objects().map(Letter::of),
        o.getJSONArray("badges").objects().map(Award::of),
        given.keys().asSequence().associate { it.toInt() to Award.of(given.getJSONObject(it)) })
    }
  }
}

/** 只有最后一次请求算数，前面的结果回来了也不用 */
class Ticket {
  private var current = 0
  fun next(): Int = ++current
  fun valid(id: Int) = id == current
}
