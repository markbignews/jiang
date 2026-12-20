// 把画稿画到画布上。颜色、动作都在这里，对应 iOS 的 Paper.swift 和 Character.swift。
package app.jiang.ui

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import app.jiang.core.Curve
import app.jiang.core.Layer
import app.jiang.core.Prop
import app.jiang.core.Pt
import app.jiang.core.Scene
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

private val palette = mapOf(
  "@p" to ("#faf6ec" to "#3c4043"), "@k" to ("#1e1b18" to "#f1f3f4"), "@b" to ("#8a5a35" to "#f6c99b"),
  "@g" to ("#7a6248" to "#dcc7ae"), "@s" to ("#5f5850" to "#d2d5d9"), "@l" to ("#8a7f70" to "#a9aeb4"),
  "@r" to ("#b3a894" to "#70757a"), "@f" to ("#fffdf7" to "#4a4e52"), "@sel" to ("#f0e2c8" to "#686d72"),
  "@on" to ("#8a5a35" to "#ffffff"), "@dot" to ("#8a5a35" to "#f6c99b"), "@hd" to ("#e9d5b4" to "#8b9096"),
  "@down" to ("#ecc98f" to "#8a5a35"), "@halo" to ("#faf6ec" to "#f1f3f4"), "@wk" to ("#1e1b18" to "#bdc1c6"),
  "@ink" to ("#1e1b18" to "#1e1b18"),
)
fun argb(name: String, dark: Boolean): Int {
  val hex = if (name[0] == '#') name else palette.getValue(name).let { if (dark) it.second else it.first }
  return (0xFF000000 or hex.drop(1).toLong(16)).toInt()
}

fun Curve.outline() = Path().also { p ->
  for (c in this) {
    val v = FloatArray(c.v.size) { c.v[it].toFloat() }
    when (c.op) {
      'M' -> p.moveTo(v[0], v[1])
      'L' -> p.lineTo(v[0], v[1])
      'Q' -> p.quadTo(v[0], v[1], v[2], v[3])
      'C' -> p.cubicTo(v[0], v[1], v[2], v[3], v[4], v[5])
      else -> p.close()
    }
  }
}
private fun Scene.shape(): Path? {
  (drawn as? Path)?.let { return it }
  val curve = path
  val e = ellipse
  val made = when {
    curve != null && pen != null -> Path().also { p ->
      for (poly in pen.polygons(curve)) {
        poly.forEachIndexed { i, q ->
          if (i == 0) p.moveTo(q.x.toFloat(), q.y.toFloat()) else p.lineTo(q.x.toFloat(), q.y.toFloat())
        }
        p.close()
      }
    }
    curve != null -> curve.outline()
    e != null -> Path().also {
      it.addOval(
        RectF(
          (e[0] - e[2]).toFloat(), (e[1] - e[3]).toFloat(), (e[0] + e[2]).toFloat(), (e[1] + e[3]).toFloat()),
        Path.Direction.CW)
    }
    else -> return null
  }
  drawn = made
  return made
}

class Inker(
  val dark: Boolean,
  /** 图标和话筒：深色模式里线条变浅 */
  private val controls: Boolean = false,
  /** 奖牌屏幕的图：浅色里也要画白边 */
  private val fixedHalo: Boolean = false,
  private val mood: String = "", private val t: Double = 0.0, private val still: Boolean = false,
  private val prop: Prop? = null, private val ribbon: Scene? = null,
) {
  private val act = prop?.act.orEmpty()
  private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
  private val matrix = Matrix()

  private fun color(key: String): Int? = when {
    key == "@halo" && fixedHalo -> argb("#fffdf7", false)
    key == "@halo" && !dark -> null
    key == "@ink" && controls -> argb("@k", dark)
    else -> argb(key, dark)
  }

  /** 把画稿 box 那一块等比放进 (x, y, w, h) */
  fun render(canvas: Canvas, node: Scene, box: List<Double>, x: Float, y: Float, w: Float, h: Float, alpha: Float = 1f) {
    val k = min(w / box[2], h / box[3]).toFloat()
    canvas.save()
    canvas.translate(x + (w - box[2].toFloat() * k) / 2, y + (h - box[3].toFloat() * k) / 2)
    canvas.scale(k, k)
    canvas.translate(-box[0].toFloat(), -box[1].toFloat())
    draw(canvas, node, alpha)
    canvas.restore()
  }

  fun draw(canvas: Canvas, node: Scene, parent: Float = 1f) {
    if (node.hidden) return
    var alpha = parent * (node.opacity ?: 1.0).toFloat()
    canvas.save()
    node.transform?.let { a ->
      matrix.setValues(
        floatArrayOf(
          a[0].toFloat(), a[2].toFloat(), a[4].toFloat(), a[1].toFloat(), a[3].toFloat(), a[5].toFloat(),
          0f, 0f, 1f))
      canvas.concat(matrix)
    }
    for (key in node.names.orEmpty()) {
      if (key == "slot-chest" && ribbon != null) {
        canvas.translate(50f, 82f)
        canvas.scale(0.4f, 0.4f)
        draw(canvas, ribbon, alpha)
        canvas.restore()
        return
      }
      val part = when (key) {
        "slot-front" -> prop?.front
        "slot-head" -> prop?.head
        "slot-hand" -> prop?.hand
        "slot-behind" -> prop?.behind
        else -> null
      }
      if (part != null) {
        draw(canvas, part, alpha)
        canvas.restore()
        return
      }
      val seen = pose(key, node, canvas)
      if (seen <= 0f) {
        canvas.restore()
        return
      }
      alpha *= seen
    }
    node.shape()?.let { shape ->
      node.fill?.let(::color)?.let {
        paint.style = Paint.Style.FILL
        paint.color = it
        paint.alpha = (alpha * 255).toInt()
        canvas.drawPath(shape, paint)
      }
      node.stroke?.let(::color)?.let {
        paint.style = Paint.Style.STROKE
        paint.color = it
        paint.alpha = (alpha * 255).toInt()
        paint.strokeWidth = (node.strokeWidth ?: 1.0).toFloat()
        paint.strokeCap = if (node.cap == "round") Paint.Cap.ROUND else Paint.Cap.BUTT
        paint.strokeJoin = if (node.join == "round" || node.stroke == "@halo") Paint.Join.ROUND else Paint.Join.MITER
        canvas.drawPath(shape, paint)
      }
    }
    node.children?.forEach { draw(canvas, it, alpha) }
    canvas.restore()
  }

  /** 设备图和拉炮的图层 */
  fun layers(canvas: Canvas, list: List<Pair<Layer, Path>>, faint: Boolean = false, dimmed: Boolean = false) {
    for ((l, path) in list) {
      val alpha = (if (faint) l.dim ?: l.opacity else l.opacity).toFloat()
      ((if (dimmed) l.dimFill else null) ?: l.fill)?.let {
        paint.style = Paint.Style.FILL
        paint.color = argb(it, dark)
        paint.alpha = (alpha * 255).toInt()
        canvas.drawPath(path, paint)
      }
      l.stroke?.let {
        paint.style = Paint.Style.STROKE
        paint.color = argb(it, dark)
        paint.alpha = (alpha * 255).toInt()
        paint.strokeWidth = l.strokeWidth.toFloat()
        paint.strokeJoin = Paint.Join.ROUND
        canvas.drawPath(path, paint)
      }
    }
  }

  /** 这个部件现在怎么动。返回不透明度，0 就是不画 */
  private fun pose(key: String, node: Scene, c: Canvas): Float {
    val time = if (still) 0.0 else t
    fun phase(d: Double, delay: Double = 0.0) = max(0.0, time - delay) % d / d
    fun wave(d: Double, a: Double, b: Double) =
      if (still) (a + b) / 2 else a + (b - a) * (1 - cos(time * PI / d)) / 2
    fun pivot(x: Double, y: Double, degrees: Double = 0.0, sx: Double = 1.0, sy: Double = 1.0) {
      c.translate(x.toFloat(), y.toFloat())
      c.rotate(degrees.toFloat())
      c.scale(sx.toFloat(), sy.toFloat())
      c.translate(-x.toFloat(), -y.toFloat())
    }
    fun move(x: Double, y: Double) = c.translate(x.toFloat(), y.toFloat())
    val joy = mood == "happy" || act == "a1" || act == "a3"
    val sleep = act == "a4"
    when (key) {
      "c-all" ->
        if (mood == "happy" && time < 1.56 && !still) {
          val u = phase(0.52)
          val squash = max(0.0, 1 - abs(u - 0.12) * 7)
          move(0.0, -20 * max(0.0, sin((u - 0.16) / 0.84 * PI)))
          pivot(76.0, 158.0, 0.0, 1 + 0.05 * squash, 1 - 0.06 * squash)
        } else if (act == "a3") {
          pivot(76.0, 158.0, wave(1.1, -5.0, 5.0))
        } else if (act == "a5") {
          move(0.0, wave(0.24, 0.0, -9.0))
          pivot(76.0, 158.0, wave(0.24, -4.0, 4.0))
        }
      "c-tail" -> node.origin?.let {
        pivot(it[0], it[1], wave(if (mood == "happy") 0.25 else if (mood == "listen") 0.45 else 2.6, -4.0, 7.0))
      }
      "c-head" -> {
        var a = 0.0
        var y = 0.0
        if (mood == "listen") a = wave(1.3, -8.0, 5.0)
        if (mood == "nope" && time < 0.8 && !still) a = 4 * sin(time * PI / 0.16)
        when (act) {
          "a0" -> {
            a = wave(2.4, -3.0, 3.0)
            y = wave(2.4, 3.0, 5.0)
          }
          "a1" -> y = wave(0.46, 0.0, 11.0)
          "a2" -> a = wave(0.9, -8.0, 5.0)
          "a4" -> {
            val u = phase(2.8)
            a = if (u < 0.7) u * 9 / 0.7 else if (u < 0.78) 9 - (u - 0.7) * 137.5 else (u - 1) * 2 / 0.22
            y = a * 8 / 9
          }
          "a6" -> a = wave(1.6, -8.0, 5.0)
          "a7" -> a = wave(1.0, -7.0, 7.0)
        }
        move(0.0, y)
        pivot(76.0, 98.0, a)
      }
      "eye" -> {
        if (joy || sleep) return 0f
        val blink = max(0.0, 1 - abs(phase(4.6) * 4.6 - 4.4) / 0.14)
        pivot(74.0, 65.0, 0.0, 1.0, 1 - blink * 0.92)
      }
      "joy" -> return if (joy) 1f else 0f
      "zz" -> return if (sleep) 1f else 0f
      "ra", "la" -> {
        val right = key == "ra"
        val arms = mood == "happy" || mood == "catch" || act == "a5" || act == "a7"
        if (!arms && !(right && act == "a6")) return 0f
        val a = when {
          act == "a5" -> if (right) wave(0.24, -16.0, 26.0) else wave(0.24, 26.0, -16.0)
          mood == "catch" -> 0.0
          else -> wave(if (act == "a6") 1.0 else if (act == "a7") 0.5 else 0.26, -7.0, 9.0)
        }
        pivot(if (right) 108.0 else 44.0, 128.0, a)
      }
      "beat" -> wave(0.55, 1.0, 1.09).let { pivot(74.0, 118.0, 0.0, it, it) }
      "flip" -> pivot(74.0, 120.0, 0.0, cos(max(0.0, phase(2.4) - 0.45) / 0.55 * PI))
      "tp1" -> move(0.0, wave(0.17, -6.0, 3.0))
      "tp2" -> move(0.0, wave(0.17, 3.0, -6.0))
      "stm", "z1", "z2", "drop" -> if (!still) {
        val u = phase(if (key == "stm") 1.5 else if (key == "drop") 0.7 else 2.8, if (key == "z2") 1.4 else 0.0)
        when (key) {
          "stm" -> move(0.0, 8 - u * 16)
          "drop" -> move(3 * u, 18 * u)
          else -> move(15 * u, -22 * u)
        }
        return max(0.01, sin(u * PI)).toFloat()
      }
      "bfly" -> {
        val points = listOf(Pt(0.0, 0.0), Pt(34.0, -9.0), Pt(62.0, 6.0), Pt(26.0, 12.0), Pt(0.0, 0.0))
        val z = phase(4.2) * 4
        val i = min(3, z.toInt())
        points[i].mix(points[i + 1], z - i).let { move(it.x, it.y) }
      }
      "wing" -> pivot(22.0, 8.0, 0.0, wave(0.16, 1.0, 0.35))
    }
    return 1f
  }
}
