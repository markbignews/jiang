// 手绘的笔：把一条路径重画成粗细不匀、会抖、偶尔断开的单线。和 iOS 的 Ink.swift 逐点一致。
package app.jiang.core

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import org.json.JSONArray

data class Pt(val x: Double, val y: Double) {
  fun mix(b: Pt, t: Double) = Pt(x + (b.x - x) * t, y + (b.y - y) * t)
  fun distance(p: Pt) = hypot(p.x - x, p.y - y)
}

data class Cmd(val op: Char, val v: List<Double>) {
  constructor(op: Char, vararg n: Number) : this(op, n.map { it.toDouble() })
}

typealias Curve = List<Cmd>

private val sizes = mapOf('M' to 2, 'L' to 2, 'C' to 6, 'Q' to 4, 'Z' to 0)

fun curveOf(a: JSONArray): Curve =
  List(a.length()) { i ->
    val c = a.getJSONArray(i)
    val op = c.getString(0)[0]
    require(sizes[op] == c.length() - 1) { "Invalid path" }
    Cmd(op, List(c.length() - 1) { c.getDouble(it + 1) })
  }

/** 按长度在路径上取点 */
class Measure(path: Curve, steps: Int = 128) {
  private val points = ArrayList<Pt>()
  private val lengths = ArrayList<Double>()
  val length get() = lengths.lastOrNull() ?: 0.0

  init {
    var start = Pt(0.0, 0.0)
    for (cmd in path) {
      val v = cmd.v
      when (cmd.op) {
        'Z' -> add(start)
        'M' -> {
          start = Pt(v[0], v[1])
          add(start)
        }
        'L' -> add(Pt(v[0], v[1]))
        else -> {
          val a = points.lastOrNull() ?: start
          val b = Pt(v[0], v[1])
          val c = Pt(v[2], v[3])
          val d = if (v.size == 6) Pt(v[4], v[5]) else null
          for (i in 1..steps) {
            val t = i.toDouble() / steps
            val m = b.mix(c, t)
            val q = a.mix(b, t).mix(m, t)
            add(if (d == null) q else q.mix(m.mix(c.mix(d, t), t), t))
          }
        }
      }
    }
  }

  private fun add(p: Pt) {
    lengths.add(length + (points.lastOrNull()?.distance(p) ?: 0.0))
    points.add(p)
  }

  fun at(distance: Double): Pt {
    if (points.isEmpty()) return Pt(0.0, 0.0)
    val d = max(0.0, min(length, distance))
    var a = 0
    var b = points.size - 1
    while (b - a > 1) {
      val m = (a + b) / 2
      if (lengths[m] <= d) a = m else b = m
    }
    val l = lengths[b] - lengths[a]
    return points[a].mix(points[b], if (l == 0.0) 0.0 else (d - lengths[a]) / l)
  }
}

data class Pen(
  val w: Double = 1.7, val s: Double = 1.0, val j: Double = 0.8, val br: Double = 1.0,
  val gap: Double = 0.0, val k: Double = 1.0,
) {
  fun polygons(path: Curve): List<List<Pt>> {
    val subs = ArrayList<MutableList<Cmd>>()
    for (cmd in path) {
      if (cmd.op == 'M') subs.add(ArrayList())
      subs.lastOrNull()?.add(cmd)
    }
    val out = ArrayList<List<Pt>>()
    subs.forEachIndexed { n, sub ->
      val m = Measure(sub, 64)
      val l = m.length * (1 - gap)
      if (l <= 0) return@forEachIndexed
      val step = max(2 * k, min(5 * k, l / 6))
      val count = max(2, ceil(l / step - 1e-6).toInt())
      val q = s * 13 + n * 7
      val cut = if (br != 0.0 && l > 90 * k && rnd(q) > 0.55) 0.2 + rnd(q + 1) * 0.6 else -1.0
      val left = ArrayList<Pt>()
      val right = ArrayList<Pt>()
      fun flush() {
        if (left.size > 1) out.add(left + right.reversed())
        left.clear()
        right.clear()
      }
      for (i in 0..count) {
        val d = i.toDouble() / count * l
        if (cut > 0 && abs(d - cut * l) < 2.6 * k) {
          flush()
          continue
        }
        val p = m.at(d)
        val e = m.at(d + 0.6)
        val o = m.at(d - 0.6)
        val length = e.distance(o).let { if (it == 0.0) 1.0 else it }
        val nx = -(e.y - o.y) / length
        val ny = (e.x - o.x) / length
        val off = noise(d / (15 * k), q) * j * k
        val h = w * k / 2 * (0.72 + 0.38 * noise(d / (26 * k), q + 3)) *
          (if (i == 0 || i == count) 0.45 else 1.0)
        left.add(Pt(p.x + nx * (off + h), p.y + ny * (off + h)))
        right.add(Pt(p.x + nx * (off - h), p.y + ny * (off - h)))
      }
      flush()
    }
    return out
  }

  companion object {
    fun rnd(seed: Double): Double {
      val x = sin(seed * 127.1 + 311.7) * 43758.5453
      return x - floor(x)
    }
    fun noise(t: Double, s: Double): Double {
      val i = floor(t)
      val f = t - i
      val u = f * f * (3 - 2 * f)
      return (rnd(i + s * 57) * (1 - u) + rnd(i + 1 + s * 57) * u) * 2 - 1
    }
  }
}
