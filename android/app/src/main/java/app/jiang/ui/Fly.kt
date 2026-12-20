// 会动的几样：纸飞机、纸条折叠、奖章翻转、彩纸。
package app.jiang.ui

import android.graphics.Canvas as Board
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.jiang.JiangApp
import app.jiang.core.Award
import app.jiang.core.Box as Frame
import app.jiang.core.Cmd
import app.jiang.core.Confetti
import app.jiang.core.Flight
import app.jiang.core.Layer
import app.jiang.core.Pen
import app.jiang.core.Pt
import app.jiang.core.Scene
import app.jiang.core.objects
import java.time.Instant
import java.time.ZoneId
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlinx.coroutines.launch
import org.json.JSONObject

// MARK: 纸飞机

private val string by lazy { Scene(library.art.tagString, stroke = "@wk", strokeWidth = 2.4) }
private val tagBox = listOf(0.0, 14.0, 120.0, 140.0)
private val planeBox = listOf(0.0, 0.0, 120.0, 92.0)

/** 画一条航线的某一刻。单位 dp，坐标原点是屏幕左上角 */
class FlightArt(private val flight: Flight, private val award: Award?, private val dark: Boolean) {
  private val route = PathMeasure(flight.path.outline(), false)
  private val segment = Path()
  private val ink = Inker(dark)
  private val dots = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    style = Paint.Style.STROKE
    strokeWidth = 2.4f
    strokeCap = Paint.Cap.ROUND
    pathEffect = DashPathEffect(floatArrayOf(1f, 10f), 0f)
    color = argb("@b", dark)
  }

  fun draw(c: Board, t: Double) {
    if (t < 0) return
    // 点从起点排起，飞过的部分才露出来，所以点不会跟着跑
    val fade = min(max((t - flight.duration + 0.15) / 0.7, 0.0), 1.0)
    if (fade < 1) {
      segment.rewind()
      route.getSegment(0f, (route.length * flight.progress(t)).toFloat(), segment, true)
      dots.alpha = ((1 - fade) * 255).toInt()
      c.drawPath(segment, dots)
    }
    val b = flight.badgeAt(t)
    if (b != null && award != null) {
      val w = b.width.toFloat()
      c.save()
      c.translate(b.frame.x.toFloat(), b.frame.y.toFloat())
      c.rotate(b.frame.degrees.toFloat())  // 绕挂点摆
      if (b.string) ink.render(c, string, tagBox, -w / 2, 0f, w, w * 140 / 120)
      ink.render(c, medalScene(award.spec, 1.4), tagBox, -w / 2, 0f, w, w * 140 / 120)
      c.restore()
    }
    flight.planeAt(t)?.let { p ->
      val w = flight.planeWidth.toFloat()
      c.save()
      c.translate(p.x.toFloat(), p.y.toFloat())
      c.rotate(p.degrees.toFloat())
      ink.render(c, library.art.plane, planeBox, -w / 2, -0.383f * w, w, w * 92 / 120)
      c.restore()
    }
  }
}

@Composable fun Airborne(flight: Flight, award: Award? = null, time: () -> Double) {
  val dark = LocalDark.current
  val art = remember(flight, award, dark) { FlightArt(flight, award, dark) }
  Canvas(Modifier.fillMaxSize()) { sketch { art.draw(it, time()) } }
}

@Composable fun Takeoff(card: Spot) {
  val t = clock()
  Box(Modifier.fillMaxSize()) {
    val w = screenWidth()
    val flight = remember { card.frame?.let { Flight.takeoff(Pt(it.midX, it.midY), w) } }
    if (flight != null) Airborne(flight) { t.doubleValue - 0.85 }
  }
}
/** 页面宽，单位 dp */
@Composable fun screenWidth(): Double =
  LocalWindowInfo.current.containerSize.width / LocalDensity.current.density.toDouble()

// MARK: 纸条折成飞机（起飞前 0.85 秒）

private val easeInOut = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)

class Fold(progress: Double) {
  private val i: Int
  private val u: Float

  init {
    val p = easeInOut.transform(progress.toFloat().coerceIn(0f, 1f))
    i = times.indexOfLast { it <= p }.coerceIn(0, times.size - 2)
    u = (p - times[i]) / (times[i + 1] - times[i])
  }
  private fun pose(k: Int) = poses[i][k] + (poses[i + 1][k] - poses[i][k]) * u
  val scaleX get() = pose(0)
  val scaleY get() = pose(1)
  val degrees get() = pose(2)
  val shape = object : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) = Outline.Generic(
      androidx.compose.ui.graphics.Path().apply {
        for (k in 0 until 5) {
          val x = (shapes[i][k * 2] + (shapes[i + 1][k * 2] - shapes[i][k * 2]) * u) * size.width
          val y = (shapes[i][k * 2 + 1] + (shapes[i + 1][k * 2 + 1] - shapes[i][k * 2 + 1]) * u) * size.height
          if (k == 0) moveTo(x, y) else lineTo(x, y)
        }
        close()
      })
  }
  private companion object {
    val times = floatArrayOf(0f, 0.3f, 0.58f, 0.82f, 1f)
    val poses = listOf(
      floatArrayOf(1f, 1f, 0f), floatArrayOf(0.62f, 0.8f, 0f), floatArrayOf(0.56f, 0.8f, 0f),
      floatArrayOf(0.5f, 0.8f, 12f), floatArrayOf(0.3f, 0.6f, 62f))
    val sheet = floatArrayOf(0f, 0f, 0.5f, 0f, 1f, 0f, 1f, 1f, 0f, 1f)
    val house = floatArrayOf(0f, 0.45f, 0.5f, 0f, 1f, 0.45f, 1f, 1f, 0f, 1f)
    val dart = floatArrayOf(0.28f, 1f, 0.5f, 0f, 0.72f, 1f, 0.6f, 1f, 0.4f, 1f)
    val shapes = listOf(sheet, sheet, house, dart, dart)
  }
}
/** 先转，再压扁，所以要两层 */
fun Modifier.fold(progress: Double): Modifier {
  if (progress <= 0) return this
  val f = Fold(progress)
  return graphicsLayer {
    scaleX = f.scaleX
    scaleY = f.scaleY
    alpha = if (progress >= 1) 0f else 1f
  }.graphicsLayer {
    rotationZ = f.degrees
    shape = f.shape
    clip = true
  }
}

// MARK: 奖章翻面

val Award.date: String
  get() = Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).let { "${it.monthValue}.${it.dayOfMonth}" }

@Composable fun Coin(award: Award, angle: Double, modifier: Modifier = Modifier) {
  val turn = angle * PI / 180
  val back = cos(turn) < 0
  val side = abs(sin(turn)) * 5
  val edge = remember(award.spec) { library.edge(award.spec) }
  Box(modifier.size(176.dp, 184.dp), contentAlignment = Alignment.Center) {
    val face = Modifier.size(176.dp, 182.8.dp)
    // 侧面：左右各错开一点，转到侧面时看得出厚度
    for (sign in listOf(-1, 1)) {
      Sketch(
        edge, face.offset(x = (sign * side).dp).graphicsLayer {
          rotationY = angle.toFloat()
          cameraDistance = 12f
        }, medalBox)
    }
    Box(
      face.graphicsLayer {
        rotationY = (angle + if (back) 180 else 0).toFloat()
        cameraDistance = 12f
      }, contentAlignment = Alignment.Center,
    ) {
      Sketch(medalScene(award.spec, back = back), Modifier.fillMaxSize(), medalBox)
      if (back) {
        // 字号跟着奖章走，不跟系统字号
        val k = LocalDensity.current.fontScale
        fun style(size: Float) = TextStyle(Color(0xFF1E1B18), (size / k).sp, fontFamily = hand)
        Column(Modifier.width(98.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
          BasicText(award.name, style = style(min(19f, 91f / max(1, award.name.length))), maxLines = 1)
          BasicText(award.date, style = style(13f), maxLines = 1)
        }
      }
    }
  }
}

@Composable fun Turnable(award: Award, modifier: Modifier = Modifier, tick: () -> Unit) {
  val still = LocalStill.current
  val density = LocalDensity.current.density
  val scope = rememberCoroutineScope()
  val angle = remember { Animatable(0f) }
  fun settle(to: Float) {
    tick()
    scope.launch { if (still) angle.snapTo(to) else angle.animateTo(to, tween(360, easing = EaseOut)) }
  }
  Coin(
    award, angle.value.toDouble(),
    modifier.draggable(
      rememberDraggableState { dx -> scope.launch { angle.snapTo(angle.value + dx / density * 1.1f) } },
      Orientation.Horizontal, enabled = !still,
      onDragStopped = { v -> settle(((angle.value + v / density * 0.25f) / 180).roundToInt() * 180f) })
      .clickable(remember { MutableInteractionSource() }, null, role = Role.Button) {
        settle(((angle.targetValue / 180).roundToInt() + 1) * 180f)
      }.semantics { contentDescription = award.name + "，翻面" })
}

private val rising = CubicBezierEasing(0.2f, 0.9f, 0.3f, 1f)
private val turning = CubicBezierEasing(0.15f, 0.7f, 0.25f, 1f)

/** 小猫接住以后，奖章转着升起来 */
@Composable fun RisingAward(award: Award, cat: Frame, clock: () -> Double) {
  val time = max(0.0, clock())
  val rise = rising.transform(min(1.0, time / 1.15).toFloat())
  val turn = turning.transform(min(1.0, time / 1.5).toFloat())
  val y = cat.y - 104
  val pop = min(1.0, max(0.0, (time - 0.35) / 0.7)).toFloat()
  Sketch(
    library.art.burst,
    Modifier.offset((cat.midX - 120).dp, (y - 100).dp).size(240.dp, 200.dp).graphicsLayer {
      scaleX = 0.4f + 0.72f * pop
      scaleY = scaleX
      alpha = sin(pop * PI).toFloat().coerceIn(0f, 1f)
    }, controls = true)
  Coin(
    award, -900.0 * (1 - turn),
    Modifier.offset((cat.midX + (1 - rise) - 88).dp, (y + (1 - rise) * 217 - 92).dp).graphicsLayer {
      scaleX = 0.205f + 0.795f * rise
      scaleY = scaleX
    })
}

// MARK: 彩纸

private var tube: List<Pair<Layer, Path>>? = null

@Composable fun ConfettiLayer() {
  val app = LocalContext.current.applicationContext as JiangApp
  val t = clock()
  val art = remember {
    val layers = tube ?: JSONObject(app.art("confetti")).getJSONObject("tube").getJSONArray("layers").objects()
      .map(Layer::of).map { it to it.path.outline() }.also { tube = it }
    ConfettiArt(layers)
  }
  Canvas(Modifier.fillMaxSize()) {
    sketch { art.draw(it, t.doubleValue, size.width / density, size.height / density) }
  }
}

private class ConfettiArt(private val tube: List<Pair<Layer, Path>>) {
  private val ink = Inker(false)
  private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
  private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    style = Paint.Style.STROKE
    strokeCap = Paint.Cap.ROUND
    strokeJoin = Paint.Join.ROUND
  }
  private val path = Path()

  fun draw(c: Board, t: Double, w: Float, h: Float) {
    if (t >= Confetti.DURATION) return
    val alpha = (Confetti.opacity(t) * 255).toInt()
    val u = min(w, h * 0.9f)
    c.save()
    c.translate(w / 2, h / 2)
    tubes(c, t, u, h)
    for (p in Confetti.pieces) piece(c, p, t, u, h, alpha)
    c.restore()
  }

  private fun tubes(c: Board, t: Double, u: Float, h: Float) {
    val gone = min(1.0, max(0.0, (t - 1.25) / 0.45))
    if (gone >= 1) return
    val bang = Confetti.BANG
    val e = min(1.0, t / 0.22) - 1
    val enter = 1 + 2.4 * e * e * e + 1.4 * e * e
    val out = (1 - enter) * 0.35 + gone * gone * 0.5
    val shake = if (t > 0.2 && t < bang) sin(t * 95) * 0.035 else 0.0
    val kick = if (t > bang) exp(-(t - bang) * 9) * 0.055 else 0.0
    val squeeze = if (t > bang - 0.12 && t < bang) 0.93f else 1f
    val w = 0.2f * u
    for (side in listOf(-1.0, 1.0)) {
      c.save()
      c.translate((side * (0.43 + out * 0.6) * u).toFloat(), ((0.37 + out) * h).toFloat())
      c.rotate((-side * (0.62 + shake) * 180 / PI).toFloat())
      c.translate(0f, (kick * u).toFloat())
      c.scale(2 - squeeze, squeeze)
      c.translate(-w / 2, -w * 1.4f * 0.2f)
      c.scale(w / 100, w / 100)
      ink.layers(c, tube)
      c.restore()
    }
  }

  private fun piece(c: Board, p: Confetti.Piece, t: Double, u: Float, h: Float, alpha: Int) {
    val at = p.path[min(p.path.size - 1, (t * 60).roundToInt())] ?: return
    val s = (p.size * u).toFloat()
    val age = at.age
    c.save()
    c.translate((at.x * u * 1.04).toFloat(), (at.y * h).toFloat())
    c.rotate(((p.phase + p.spin * age * (if (age < 1) 1.0 else 0.55 + 0.45 / age)) * 180 / PI).toFloat())
    if (p.kind == Confetti.Kind.RECT || p.kind == Confetti.Kind.DOT) {
      c.scale(1f, (0.18 + 0.82 * abs(cos(p.phase + p.flip * age))).toFloat())
    }
    path.rewind()
    fun add(first: Boolean, x: Float, y: Float) = if (first) path.moveTo(x, y) else path.lineTo(x, y)
    when (p.kind) {
      Confetti.Kind.RECT -> {
        add(true, -s * 0.75f, -s * 0.45f)
        add(false, s * 0.7f, -s * 0.5f)
        add(false, s * 0.78f, s * 0.42f)
        add(false, -s * 0.7f, s * 0.5f)
        path.close()
      }
      Confetti.Kind.DOT -> path.addOval(-s * 0.5f, -s * 0.46f, s * 0.5f, s * 0.46f, Path.Direction.CW)
      Confetti.Kind.STAR -> {
        for (k in 0 until 10) {
          val a = k * PI / 5
          val r = s * (if (k % 2 == 1) 0.32 else 0.74)
          add(k == 0, (sin(a) * r).toFloat(), (-cos(a) * r).toFloat())
        }
        path.close()
      }
      Confetti.Kind.CURL -> for (k in 0..24) {
        val f = k / 24.0
        add(k == 0, ((f - 0.5) * s * 3).toFloat(), (sin(f * 11 + age * 5) * s * 0.36).toFloat())
      }
    }
    fun stroke(color: String, width: Float) {
      line.color = argb(color, false)
      line.alpha = alpha
      line.strokeWidth = width
      c.drawPath(path, line)
    }
    if (p.kind == Confetti.Kind.CURL) {
      stroke("#1e1b18", u * 0.0125f)
      stroke(p.color, u * 0.0085f)
    } else {
      fill.color = argb(p.color, false)
      fill.alpha = alpha
      c.drawPath(path, fill)
      stroke("#1e1b18", max(0.8f, u * 0.0042f))
    }
    c.restore()
  }
}

/** 话筒两边的声波。单位：以 168 宽的话筒为准，原点在话筒中心 */
fun waves(c: Board, ink: Inker, level: Double, frame: Int) {
  for (sign in listOf(-1.0, 1.0)) for (i in 0 until 3) {
    val r = 92 + i * (6 + level * 9) + frame % 2 * 2.0
    ink.draw(
      c, Scene(
        listOf(
          Cmd('M', sign * r * 0.85, -r * 0.53),
          Cmd('Q', sign * r * 1.15, 0.0, sign * r * 0.85, r * 0.53)),
        "@k", Pen(1.6, (i + frame).toDouble(), 0.7)))
  }
}
