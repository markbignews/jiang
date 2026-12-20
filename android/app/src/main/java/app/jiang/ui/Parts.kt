// 手绘控件：边框、按钮、文字、奖章、小猫、设备图。尺寸和 iOS 的 pt 一一对应，用 dp。
package app.jiang.ui

import android.graphics.Canvas as Board
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DoubleState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.jiang.JiangApp
import app.jiang.R
import app.jiang.core.BadgeSpec
import app.jiang.core.Box as Frame
import app.jiang.core.Catalog
import app.jiang.core.Cmd
import app.jiang.core.CubePose
import app.jiang.core.Curve
import app.jiang.core.DeviceArt
import app.jiang.core.Kind
import app.jiang.core.Pen
import app.jiang.core.Scene
import kotlin.math.min
import kotlin.math.sin

val LocalDark = staticCompositionLocalOf { false }
val LocalStill = staticCompositionLocalOf { false }
val hand = FontFamily(Font(R.font.jiang_hand))
val library get() = Catalog.shared

@Composable fun paper(name: String) = Color(argb(name, LocalDark.current))

/** 从 0 开始走的秒数。key 变了就重新走 */
@Composable fun clock(vararg keys: Any?, running: Boolean = true): DoubleState {
  val t = remember(*keys) { mutableDoubleStateOf(0.0) }
  LaunchedEffect(t, running) {
    if (!running) return@LaunchedEffect
    val before = t.doubleValue
    val start = withFrameNanos { it }
    while (true) withFrameNanos { t.doubleValue = before + (it - start) / 1e9 }
  }
  return t
}

// MARK: 文字

@Composable fun Script(
  text: String, size: Int = 17, modifier: Modifier = Modifier, color: String = "@k",
  align: TextAlign = TextAlign.Start, maxLines: Int = Int.MAX_VALUE,
) = BasicText(
  text, modifier, TextStyle(
    color = paper(color), fontFamily = hand, fontSize = size.sp, lineHeight = (size * 1.5).sp, textAlign = align),
  maxLines = maxLines)

@Composable fun Field(
  value: String, onChange: (String) -> Unit, hint: String, label: String, modifier: Modifier = Modifier,
  size: Int = 17, align: TextAlign = TextAlign.Start, minLines: Int = 1, maxLines: Int = 1, enabled: Boolean = true,
  keyboard: KeyboardOptions = KeyboardOptions.Default, actions: KeyboardActions = KeyboardActions.Default,
  secret: VisualTransformation = VisualTransformation.None,
) = BasicTextField(
  value, onChange, modifier.semantics { contentDescription = label }, enabled = enabled,
  textStyle = TextStyle(
    color = paper("@k"), fontFamily = hand, fontSize = size.sp, lineHeight = (size * 1.5).sp, textAlign = align),
  keyboardOptions = keyboard, keyboardActions = actions, singleLine = maxLines == 1, minLines = minLines,
  maxLines = maxLines, visualTransformation = secret, cursorBrush = SolidColor(paper("@b")),
  decorationBox = { inner ->
    Box(contentAlignment = if (align == TextAlign.Center) Alignment.Center else Alignment.CenterStart) {
      if (value.isEmpty()) Script(hint, size, Modifier.fillMaxWidth(), "@l", align)
      Box(Modifier.fillMaxWidth()) { inner() }
    }
  })

// MARK: 边框

enum class Edge { BTN, SOFT, BOX, PILL, ROUND, LINE }

/** 圆角手绘框：起笔和收笔错开一点。w、h 的单位是 dp */
fun border(f: Edge, seed: Double, on: Boolean, w: Double, h: Double): List<Scene> {
  if (w <= 3 || h <= 0) return emptyList()
  val line = f == Edge.LINE
  val ring = f == Edge.ROUND
  val r = when (f) {
    Edge.PILL -> h / 2 - 2
    Edge.BOX -> 16.0
    Edge.BTN -> min(20.0, h / 2 - 2)
    else -> min(15.0, h / 2 - 2)
  }
  fun j(k: Int) = (Pen.rnd(w + seed * 9 + k) - 0.5) * 3
  val curve: Curve = when {
    line -> listOf(Cmd('M', 0, 2), Cmd('Q', w * 0.4, 2 + j(1), w, 2 + j(2) / 2))
    ring -> {
      val m = w / 2
      val b = h - 3
      val a = (m - 3) * 0.5523
      listOf(
        Cmd('M', m, 3), Cmd('C', m + a, 3, b, m - a, b, m), Cmd('C', b, m + a, m + a, b, m, b),
        Cmd('C', m - a, b, 3, m + a, 3, m), Cmd('C', 3, m - a, m - a, 3, m * 1.06, 3.5))
    }
    else -> {
      val x = w - 2
      val y = h - 2
      listOf(
        Cmd('M', 2 + r + j(1), 2 + j(2)), Cmd('L', x - r, 2 + j(3)), Cmd('Q', x + j(4) / 2, 2, x, 2 + r),
        Cmd('L', x + j(5), y - r), Cmd('Q', x, y + j(6) / 2, x - r, y), Cmd('L', 2 + r, y + j(7)),
        Cmd('Q', 2, y, 2, y - r), Cmd('L', 2 + j(8), 2 + r), Cmd('Q', 2, 2, 7 + r, 1.4))
    }
  }
  val out = ArrayList<Scene>()
  if (!line) out += Scene(curve, if (on) (if (ring) "@down" else "@sel") else "@f")
  val width = if (ring || f == Edge.BTN) 1.9 else if (f == Edge.PILL) 1.7 else 1.4
  out += Scene(
    curve, if (line) "@r" else if (f == Edge.SOFT && !on) "@l" else "@k", Pen(width, seed + w % 17, 0.7))
  // 主按钮底边多描一笔，看起来微微抬起
  if (f == Edge.BTN) {
    out += Scene(
      listOf(Cmd('M', r, h + 1.5), Cmd('Q', w / 2, h + 3, w - r, h + 1), Cmd('Q', w + 1, h, w + 1.5, h - r)),
      "@k", Pen(1.8, seed + 3, 0.5))
  } else if (ring) {
    out += Scene(
      listOf(Cmd('M', w * 0.2, h * 0.9), Cmd('Q', w / 2, h + 6, w * 0.82, h * 0.88)), "@k", Pen(2.0, 5.0, 0.6))
  }
  return out
}

/** 画布换成 dp 单位再画 */
inline fun DrawScope.sketch(crossinline block: (Board) -> Unit) = drawIntoCanvas {
  val c = it.nativeCanvas
  c.save()
  c.scale(density, density)
  block(c)
  c.restore()
}

@Composable fun Modifier.ink(edge: Edge = Edge.SOFT, seed: Int = 1, on: Boolean = false): Modifier {
  val dark = LocalDark.current
  return drawWithCache {
    val scenes = border(edge, seed.toDouble(), on, (size.width / density).toDouble(), (size.height / density).toDouble())
    val ink = Inker(dark)
    onDrawBehind { sketch { c -> scenes.forEach { ink.draw(c, it) } } }
  }
}
@Composable fun Rule(modifier: Modifier = Modifier) = Spacer(modifier.fillMaxWidth().height(4.dp).ink(Edge.LINE, 4))

// MARK: 按钮

/** 没有水波纹，按下往下沉 2 */
@Composable fun Modifier.press(label: String? = null, enabled: Boolean = true, on: Boolean? = null, action: () -> Unit): Modifier {
  val source = remember { MutableInteractionSource() }
  val down by source.collectIsPressedAsState()
  return offset(y = if (down) 2.dp else 0.dp).alpha(if (enabled) 1f else 0.45f)
    .clickable(source, null, enabled, role = Role.Button, onClick = action)
    .semantics {
      if (label != null) contentDescription = label
      if (on != null) selected = on
    }
}

@Composable fun LabelButton(
  title: String, modifier: Modifier = Modifier, primary: Boolean = false, on: Boolean? = null, enabled: Boolean = true,
  action: () -> Unit,
) = Box(
  modifier.press(enabled = enabled, on = on, action = action)
    .ink(if (primary) Edge.BTN else Edge.SOFT, 3, on == true)
    .defaultMinSize(if (primary) 190.dp else 44.dp, if (primary) 54.dp else 44.dp)
    .padding(horizontal = if (primary) 22.dp else 14.dp, vertical = 8.dp),
  contentAlignment = Alignment.Center,
) { Script(title, if (primary) 20 else 17, align = TextAlign.Center) }

// MARK: 画稿

@Composable fun Sketch(
  node: Scene, modifier: Modifier = Modifier, box: List<Double> = node.viewBox ?: listOf(0.0, 0.0, 40.0, 40.0),
  controls: Boolean = false,
) {
  val dark = LocalDark.current
  val ink = remember(dark, controls) { Inker(dark, controls) }
  Canvas(modifier) {
    drawIntoCanvas { ink.render(it.nativeCanvas, node, box, 0f, 0f, size.width, size.height) }
  }
}

@Composable fun Mark(name: String, side: Int = 30) {
  val node = remember(name, side) {
    val seed = when (name) {
      "gear", "back" -> 5
      "plane", "medal" -> 3
      "pencil" -> if (side == 22) 3 else 2
      "friends" -> 4
      else -> 1
    }
    Scene(library.art.icons[name], "@ink", Pen(1.9, seed.toDouble(), 0.5))
  }
  val b = if (name == "x") 22.0 else 40.0
  Sketch(node, Modifier.size(side.dp), listOf(0.0, 0.0, b, b), controls = true)
}

/** 画一枚奖章要算几百个点，算过的留着 */
private data class MedalKey(val spec: BadgeSpec, val weight: Double, val back: Boolean, val ribbon: Boolean)
private val medals = object : LinkedHashMap<MedalKey, Scene>(64, 0.75f, true) {
  override fun removeEldestEntry(eldest: MutableMap.MutableEntry<MedalKey, Scene>) = size > 140
}
fun medalScene(spec: BadgeSpec, weight: Double = 1.0, back: Boolean = false, ribbon: Boolean = false): Scene =
  medals.getOrPut(MedalKey(spec, weight, back, ribbon)) { library.medal(spec, weight, back, ribbon) }
val medalBox = listOf(8.0, 46.0, 104.0, 108.0)

@Composable fun Medal(spec: BadgeSpec, width: Int = 84, modifier: Modifier = Modifier) =
  Sketch(medalScene(spec), modifier.size(width.dp, (width * 108f / 104).dp), medalBox)

@Composable fun Plane(width: Int, modifier: Modifier = Modifier) =
  Sketch(library.art.plane, modifier.size(width.dp, (width * 92f / 120).dp))

// MARK: 小猫

@Composable fun Cat(
  seed: Int, width: Float, modifier: Modifier = Modifier, mood: String = "", tag: String? = null,
  badge: BadgeSpec? = null, interactive: Boolean = true,
) {
  val dark = LocalDark.current
  val still = LocalStill.current
  val now = clock(running = !still)
  var since by remember { mutableDoubleStateOf(0.0) }
  var tapped by remember { mutableStateOf<Double?>(null) }
  // 换了心情，动作从头开始。remember 在这一帧就生效，不会先闪一下旧的
  // 不登记读取，不然整只猫每帧都要重组
  remember(mood) {
    Snapshot.withoutReadObservation { since = now.doubleValue }
    tapped = null
  }
  val heart = remember { Scene(library.art.heart, "@b", Pen(2.5, 2.0, 0.6)) }
  val touch = if (!interactive || still) Modifier else Modifier.clickable(
    remember { MutableInteractionSource() }, null, onClickLabel = "摸摸") { tapped = now.doubleValue }
  Canvas(modifier.size(width.dp, (width * 168 / 150).dp).then(touch).semantics { contentDescription = "小猫" }) {
    val elapsed = tapped?.let { now.doubleValue - it } ?: 99.0
    val happy = elapsed < 1.6
    val feeling = if (happy) "happy" else mood
    val ink = Inker(
      dark, mood = feeling, t = if (happy) elapsed else now.doubleValue - since, still = still,
      prop = if (feeling.isEmpty()) library.props.firstOrNull { it.tag == tag } else null,
      ribbon = badge?.let { medalScene(it, 0.9, ribbon = true) })
    drawIntoCanvas { c ->
      ink.render(c.nativeCanvas, library.cats[seed.coerceIn(0, 26)], listOf(0.0, 0.0, 150.0, 168.0), 0f, 0f, size.width, size.height)
      if (elapsed < 1.2) {
        val side = 28 * density
        ink.render(
          c.nativeCanvas, heart, listOf(0.0, 0.0, 48.0, 48.0), size.width - side,
          (-34 * density * elapsed / 1.2).toFloat(), side, side, (1 - elapsed / 1.2).toFloat())
      }
    }
  }
}

// MARK: 设备图

private var devices: Map<Kind, DeviceArt>? = null

/** specs 为空时里面是空的（「正在靠近奖牌」用）。多于一枚时每 4 秒自己摇一下换一枚，只是演示 */
@Composable fun Device(kind: Kind, specs: List<BadgeSpec>, width: Int, dimmed: Boolean = false, modifier: Modifier = Modifier) {
  val app = LocalContext.current.applicationContext as JiangApp
  val art = remember(kind) {
    (devices ?: mapOf(Kind.HOLO to DeviceArt(app.art("cube")), Kind.NANO to DeviceArt(app.art("slab")))
      .also { devices = it }).getValue(kind)
  }
  val back = remember(art) { art.back.map { it to it.path.outline() } }
  val front = remember(art) { art.front.map { it to it.path.outline() } }
  val dark = LocalDark.current
  val still = LocalStill.current
  val now = clock(kind, running = specs.isNotEmpty() && (!still || specs.size > 1))
  Canvas(modifier.size(width.dp, (width * 204f / 206).dp).semantics { contentDescription = kind.label }) {
    val p = CubePose.at(now.doubleValue, specs.size, still || specs.isEmpty())
    val k = size.width / 206
    val ink = Inker(dark)
    drawIntoCanvas {
      val c = it.nativeCanvas
      c.save()
      c.translate((p.dx * density).toFloat(), 0f)
      c.rotate(p.degrees.toFloat(), size.width / 2, size.height / 2)
      c.scale(k, k)
      val faint = dimmed || specs.isEmpty()
      ink.layers(c, back, faint, dimmed)
      specs.getOrNull(p.index)?.let { spec ->
        val s = art.slot
        ink.render(
          c, medalScene(spec), medalBox, s[0].toFloat(), (s[1] + p.lift).toFloat(), s[2].toFloat(), s[3].toFloat(),
          ((if (dimmed) 0.3 else 1.0) * p.fade).toFloat())
      }
      ink.layers(c, front, faint, dimmed)
      c.restore()
    }
  }
}

// MARK: 位置

/** 记下一个控件在屏幕上的位置，飞机要从那里起飞或落到那里。单位 dp */
class Spot {
  var frame by mutableStateOf<Frame?>(null)
}
@Composable fun Modifier.spot(s: Spot): Modifier {
  val k = LocalDensity.current.density
  return onGloballyPositioned { c: LayoutCoordinates ->
    val p: Offset = c.positionInRoot()
    val new = Frame((p.x / k).toDouble(), (p.y / k).toDouble(), (c.size.width / k).toDouble(), (c.size.height / k).toDouble())
    if (new != s.frame) s.frame = new
  }
}

/** 上下飘 */
fun bob(t: Double, height: Double = 4.0): Dp = (sin(t * 3) * height).dp
