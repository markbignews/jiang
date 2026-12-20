// 画稿：猫、奖章、图标都是 assets 里的 JSON，和 iOS 用同一份。
package app.jiang.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import org.json.JSONArray
import org.json.JSONObject

fun JSONArray.doubles() = List(length()) { getDouble(it) }
fun JSONArray.strings() = List(length()) { getString(it) }
fun JSONArray.objects() = List(length()) { getJSONObject(it) }
/** 没有、null 都当成 null。org.json 的 optString 会把 null 变成 "null" */
fun JSONObject.text(key: String): String? = if (isNull(key)) null else opt(key) as? String

data class Scene(
  val path: Curve? = null, val fill: String? = null, val pen: Pen? = null,
  val transform: List<Double>? = null, val stroke: String? = null, val strokeWidth: Double? = null,
  val opacity: Double? = null, val hidden: Boolean = false, val children: List<Scene>? = null,
  val ellipse: List<Double>? = null, val viewBox: List<Double>? = null,
  val origin: List<Double>? = null, val cap: String? = null, val join: String? = null,
  val names: List<String>? = null,
) {
  /** 画面层把算好的路径存在这里，每帧就不用重算。copy 出来的是新的一份 */
  var drawn: Any? = null

  companion object {
    fun of(o: JSONObject): Scene = Scene(
      path = o.optJSONArray("path")?.let(::curveOf),
      fill = o.text("fill"),
      pen = o.optJSONObject("pen")?.let {
        Pen(
          w = it.getDouble("w"), s = it.getDouble("s"), j = it.getDouble("j"),
          br = it.getDouble("br"), gap = it.getDouble("gap"), k = it.getDouble("k"))
      },
      transform = o.optJSONArray("transform")?.doubles(),
      stroke = o.text("stroke"),
      strokeWidth = if (o.has("strokeWidth")) o.getDouble("strokeWidth") else null,
      opacity = if (o.has("opacity")) o.getDouble("opacity") else null,
      hidden = o.optBoolean("hidden"),
      children = o.optJSONArray("children")?.objects()?.map(::of),
      ellipse = o.optJSONArray("ellipse")?.doubles(),
      viewBox = o.optJSONArray("viewBox")?.doubles(),
      origin = o.optJSONArray("origin")?.doubles(),
      cap = o.text("cap"), join = o.text("join"),
      names = o.optJSONArray("class")?.strings(),
    )
  }
}

data class BadgeSpec(
  val shape: String, val fill: String, val band: String, val deco: String, val icon: String,
) {
  fun json(): JSONObject = JSONObject().put("shape", shape).put("fill", fill).put("band", band)
    .put("deco", deco).put("icon", icon)
  /** 外观相同就是同一枚，用来判断要不要重传 */
  val key get() = listOf(shape, fill, band, deco, icon).joinToString("|")
  companion object {
    fun of(o: JSONObject) = BadgeSpec(
      o.getString("shape"), o.getString("fill"), o.getString("band"), o.getString("deco"),
      o.getString("icon"))
  }
}

class Preset(val name: String, val tag: String, val spec: BadgeSpec)
class Icon(val id: String, val tag: String, val keywords: List<String>, val path: Curve)
class Prop(
  val tag: String, val act: String, val front: Scene?, val head: Scene?, val hand: Scene?,
  val behind: Scene?,
)
class Art(
  val icons: Map<String, Curve>, val mic: Scene, val plane: Scene, val burst: Scene,
  val heart: Curve, val tagString: Curve,
)

/** 大于 0 往亮走，小于 0 往暗走 */
fun tint(hex: String, k: Double): String {
  val n = hex.drop(1).toInt(16)
  val target = if (k > 0) listOf(255, 250, 238) else listOf(74, 50, 32)
  return "#" + (0..2).joinToString("") { i ->
    val value = n shr (16 - i * 8) and 255
    (value + (target[i] - value) * abs(k)).roundToInt().toString(16).padStart(2, '0')
  }
}

/** 沿外形取点，按朝向分成亮暗五档，拼出金属圈的切面 */
class Cuts(outline: Curve) {
  val rim: List<Curve>
  val rays: Curve

  init {
    val m = Measure(outline)
    val center = Pt(60.0, 98.0)
    val p = List(96) { m.at(it / 96.0 * m.length) }
    fun polygon(points: List<Pt>): Curve =
      points.mapIndexed { i, q -> Cmd(if (i == 0) 'M' else 'L', q.x, q.y) } + Cmd('Z')
    val tones = List(5) { ArrayList<Cmd>() }
    val ray = ArrayList<Cmd>()
    for (i in 0 until 96) {
      val a = p[i]
      val b = p[(i + 1) % 96]
      val l = max(a.distance(b), 1e-10)
      var nx = (b.y - a.y) / l
      var ny = (a.x - b.x) / l
      if (nx * (a.x - 60) + ny * (a.y - 98) < 0) {
        nx = -nx
        ny = -ny
      }
      val tone = min(4, max(0, ((1 - 0.5 * nx - 0.866 * ny) * 2.5).toInt()))
      tones[tone] += polygon(listOf(a, b, center.mix(b, 0.78), center.mix(a, 0.78)))
      if (i % 8 == 0) {
        ray += polygon(listOf(center) + (i..i + 4).map { center.mix(p[it % 96], 0.76) })
      }
    }
    rim = tones
    rays = ray
  }
}

class Catalog(read: (String) -> String) {
  val art: Art
  val icons: List<Icon>
  val cats: List<Scene>
  val props: List<Prop>
  val presets: List<Preset>
  private val ribbons: List<Scene>
  private val outlines: Map<String, Curve>
  internal val cuts: Map<String, Cuts>
  private val shapes: List<String>
  private val decos: List<String>
  private val fills: List<String>
  private val bands: List<String>
  private val fillByTag: Map<String, Int>
  private val defaultIcon: Map<String, String>
  private val fallback: List<Pair<Regex, String>>

  init {
    fun names(o: JSONObject) = o.keys().asSequence().toList()
    val a = JSONObject(read("art"))
    val marks = a.getJSONObject("icons")
    art = Art(
      icons = names(marks).associateWith { curveOf(marks.getJSONArray(it)) },
      mic = Scene.of(a.getJSONObject("mic")), plane = Scene.of(a.getJSONObject("plane")),
      burst = Scene.of(a.getJSONObject("burst")), heart = curveOf(a.getJSONArray("heart")),
      tagString = curveOf(a.getJSONArray("tagString")))
    icons = JSONArray(read("icons")).objects().map {
      Icon(
        it.getString("id"), it.getString("tag"), it.getJSONArray("keywords").strings(),
        curveOf(it.getJSONArray("path")))
    }
    ribbons = JSONArray(read("ribbon")).objects().map(Scene::of)
    val c = JSONObject(read("cat"))
    cats = c.getJSONArray("looks").objects().map { Scene.of(it.getJSONObject("scene")) }
    props = c.getJSONArray("props").objects().map { o ->
      fun part(k: String) = o.optJSONObject(k)?.let(Scene::of)
      Prop(o.getString("tag"), o.getString("act"), part("front"), part("head"), part("hand"), part("behind"))
    }
    val b = JSONObject(read("badge"))
    shapes = b.getJSONArray("shapes").strings()
    decos = b.getJSONArray("decos").strings()
    fills = b.getJSONArray("fills").strings()
    bands = b.getJSONArray("bands").strings()
    val f = b.getJSONObject("fillByTag")
    fillByTag = names(f).associateWith { f.getInt(it) }
    val d = b.getJSONObject("defaultIconByTag")
    defaultIcon = names(d).associateWith { d.getString(it) }
    fallback = b.getJSONArray("keywordFallback").objects().map {
      val options = if (it.optBoolean("ignoreCase")) setOf(RegexOption.IGNORE_CASE) else emptySet()
      Regex(it.getString("pattern"), options) to it.getString("icon")
    }
    val o = b.getJSONObject("outlines")
    outlines = names(o).associateWith { curveOf(o.getJSONArray(it)) }
    cuts = outlines.mapValues { Cuts(it.value) }
    presets = b.getJSONArray("presets").objects().map {
      Preset(it.getString("name"), it.getString("tag"), BadgeSpec.of(it))
    }
  }

  fun choices(tag: String) = presets.filter { it.tag == tag }.map { it.name }

  /** 外形和边饰由名字算出来，同一个输入永远拼出同一枚 */
  fun spec(name: String, tag: String, salt: Int = 0, icon: String? = null): BadgeSpec {
    if (salt == 0) presets.firstOrNull { it.name == name }?.let { return it.spec }
    val h = name.fold(salt * 37 + 7) { n, c -> (n * 31 + c.code) % 99991 }
    val hits = icons.filter { i -> i.keywords.any { name.contains(it) } }
    val chosen = icons.firstOrNull { it.id == icon }?.id
    val local = if (hits.isNotEmpty()) hits[salt % hits.size].id
      else fallback.firstOrNull { it.first.containsMatchIn(name) }?.second ?: defaultIcon[tag] ?: "star"
    return BadgeSpec(
      shape = shapes[h % 9], fill = fills[fillByTag[tag] ?: 5], band = bands[(h shr 4) % 6],
      deco = decos[(h shr 3) % 4], icon = chosen ?: local)
  }

  fun accepts(s: BadgeSpec) = s.shape in shapes && s.fill in fills && s.band in bands &&
    s.deco in decos && icons.any { it.id == s.icon }

  /** 奖章侧面，翻转时看到的厚度 */
  fun edge(sp: BadgeSpec): Scene {
    val e = outlines[sp.shape] ?: return Scene()
    return Scene(children = listOf(Scene(e, tint(sp.fill, -0.45)), Scene(e, "@ink", Pen(2.2, 5.0, 0.5, br = 0.0))))
  }

  fun medal(sp: BadgeSpec, weight: Double = 1.0, back: Boolean = false, ribbon: Boolean = false): Scene {
    val e = outlines[sp.shape] ?: return Scene()
    val cut = cuts.getValue(sp.shape)
    val flat = sp.shape in setOf("hex", "shield", "star", "flower")
    val c = sp.fill
    val w = weight
    fun scale(k: Double) = listOf(k, 0.0, 0.0, k, 60 - 60 * k, 98 - 98 * k)
    val down = listOf(1.0, 0.0, 0.0, 1.0, 0.0, 7.0)
    val line = Pen(2 * w + 0.2, 5.0, 0.5, br = 0.0)
    val layers = ArrayList<Scene>()
    if (ribbon) {
      layers += ribbons
      layers[1] = layers[1].copy(fill = sp.band)
      layers[3] = layers[3].copy(pen = Pen(1.9 * w + 0.2, 5.0, 0.6, br = 0.0))
    }
    layers += Scene(e, transform = down, stroke = "@halo", strokeWidth = 7.0)
    layers += Scene(e, stroke = "@halo", strokeWidth = 7.0)
    layers += Scene(e, tint(c, -0.55), transform = down)
    layers += Scene(e, "@ink", line, transform = down)
    layers += Scene(e, tint(c, 0.12))
    cut.rim.forEachIndexed { i, path ->
      if (path.isNotEmpty()) {
        val col = tint(c, listOf(-0.42, -0.18, 0.12, 0.46, 0.78)[i])
        layers += Scene(path, col, stroke = col, strokeWidth = 0.5)
      }
    }
    layers += Scene(e, "@ink", line)
    layers += Scene(e, tint(c, -0.5), transform = scale(0.79))
    layers += Scene(e, tint(c, if (back) 0.2 else -0.12), transform = scale(0.745))
    layers += Scene(cut.rays, tint(c, if (back) 0.4 else 0.14))
    layers += Scene(e, "@ink", line, transform = scale(0.78))
    if (sp.deco == "double") layers += Scene(e, "@ink", line, transform = scale(0.89), opacity = 0.5)
    if (!flat) {
      val ticks = ArrayList<Cmd>()
      for (i in 0 until 16) {
        val x = cos(i * PI / 8)
        val y = sin(i * PI / 8)
        if (sp.deco == "dots") {
          layers += Scene(fill = "@ink", ellipse = listOf(60 + 38 * x, 98 + 38 * y, 1.4, 1.4))
        }
        ticks += Cmd('M', 60 + 36.2 * x, 98 + 36.2 * y)
        ticks += Cmd('L', 60 + 40 * x, 98 + 40 * y)
      }
      if (sp.deco == "ticks") layers += Scene(ticks, "@ink", Pen(1.4, 2.0, 0.1))
    }
    if (!back) {
      val path = (icons.firstOrNull { it.id == sp.icon } ?: icons[0]).path
      fun pen(n: Double) = Pen(n * w.pow(0.4), 3.0, 0.5, br = 0.0)
      layers += Scene(
        transform = listOf(1.08, 0.0, 0.0, 1.08, 34.08, if (sp.shape == "shield") 68.08 else 72.08),
        children = listOf(
          Scene(path, tint(c, -0.62), pen(6.4), transform = listOf(1.0, 0.0, 0.0, 1.0, 0.8, 2.0)),
          Scene(path, "#1e1b18", pen(6.0)), Scene(path, "#fff4dc", pen(3.1))))
    }
    layers += Scene(
      listOf(Cmd('M', 29, 78), Cmd('Q', 36, 66, 49, 62), Cmd('M', 27, 85), Cmd('L', 26, 89)),
      "#fffdf7", Pen(2.6 * w, 4.0, 0.3, br = 0.0), opacity = 0.9, hidden = flat)
    return Scene(children = layers)
  }

  companion object {
    /** App 启动时设好，见 JiangApp */
    lateinit var shared: Catalog
  }
}

/** 设置里的设备图：cube.json 是全息版，slab.json 是小方块版；彩纸的拉炮也用这种图层 */
class Layer(
  val path: Curve, val fill: String?, val stroke: String?, val strokeWidth: Double,
  val opacity: Double, val dim: Double?, val dimFill: String?,
) {
  companion object {
    fun of(o: JSONObject) = Layer(
      curveOf(o.getJSONArray("path")), o.text("fill"), o.text("stroke"), o.optDouble("strokeWidth", 1.0),
      o.optDouble("opacity", 1.0), if (o.has("dim")) o.getDouble("dim") else null, o.text("dimFill"))
  }
}

class DeviceArt(json: String) {
  val slot: List<Double>  // 奖章放哪里：x y 宽 高
  val back: List<Layer>
  val front: List<Layer>

  init {
    val o = JSONObject(json)
    slot = o.getJSONObject("badge").getJSONArray("box").doubles()
    back = o.getJSONArray("back").objects().map(Layer::of) +
      listOfNotNull(o.optJSONObject("beam")?.let(Layer::of))
    front = o.getJSONArray("front").objects().map(Layer::of)
  }
}
