// 纸飞机的三段飞行，从 iOS 的 Flight.swift 移植。
// 不要换成 animate*AsState 或 spring：位置、朝向和奖章摆动都要逐帧算。
package app.jiang.core

import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** degrees 顺时针为正 */
data class FlightFrame(val x: Double, val y: Double, val degrees: Double)
data class BadgePose(val frame: FlightFrame, val width: Double, val string: Boolean)
data class Box(val x: Double, val y: Double, val w: Double, val h: Double) {
  val midX get() = x + w / 2
  val midY get() = y + h / 2
}

class Flight private constructor(
  start: Pt, curves: List<Cmd>, val duration: Double, val planeWidth: Double, private val curveEase: Ease,
  private val badgeWidth: Double = 0.0, hold: Pt? = null, landing: Pt? = null, landingWidth: Double = 0.0,
) {
  enum class Ease {
    TAKEOFF, DELIVER, PICKUP;
    operator fun invoke(t: Double) = when (this) {
      TAKEOFF -> 0.35 * t + 0.65 * t * t * (3 - 2 * t)
      DELIVER -> t + 0.05 * sin(2 * PI * t)
      PICKUP -> t - 0.05 * sin(2 * PI * t)
    }
  }
  private class Drop(
    val from: FlightFrame, val to: Pt, val vx: Double, val startWidth: Double, val endWidth: Double,
  )

  val path: Curve = listOf(Cmd('M', start.x, start.y)) + curves
  val plane: List<FlightFrame>
  val badge: List<FlightFrame>  // 没有奖章时为空
  /** 从这一刻起，飞机钩住奖章，细绳出现 */
  val pickupTime: Double?
  private val drop: Drop?
  private val step: Double
  val releaseTime get() = max(0, badge.size - 1) * step

  init {
    val ruler = Measure(path)
    val n = (duration * 1000 / 16.7).roundToInt()
    val dt = duration / n
    step = dt
    val frames = ArrayList<FlightFrame>()
    val hooks = ArrayList<Pt>()
    for (i in 0..n) {
      val d = ruler.length * curveEase(i.toDouble() / n)
      val p = ruler.at(d)
      val f = ruler.at(d + 2)
      val b = ruler.at(d - 2)
      var g = atan2(f.y - b.y, f.x - b.x) * 180 / PI + 26  // 飞机图本身机头朝右上 26°
      frames.lastOrNull()?.let { last ->
        while (g - last.degrees > 180) g -= 360
        while (g - last.degrees < -180) g += 360
      }
      frames.add(FlightFrame(p.x, p.y, g))
      val q = g * PI / 180
      val bx = -0.02 * planeWidth
      val by = 0.19 * planeWidth
      hooks.add(Pt(p.x + bx * cos(q) - by * sin(q), p.y + bx * sin(q) + by * cos(q)))
    }

    val swing = ArrayList<FlightFrame>()
    var near = 0
    var fall: Drop? = null
    if (badgeWidth > 0) {
      fun clamp(v: Double, m: Double) = max(-m, min(m, v))
      if (hold != null) {
        val gaps = hooks.map { hypot(it.x - hold.x, it.y - hold.y) }
        near = min(gaps.indices.minBy { gaps[it] }, n - 1)
      }
      var end = n
      if (landing != null) {
        val i = hooks.indexOfFirst { it.x >= landing.x - 34 }
        end = max(2, if (i < 0) n else i)
      }
      var f = 0.0
      var v = if (hold == null) 0.0 else clamp(-(hooks[near + 1].x - hooks[near].x) / dt / 70, 8.0)
      for (i in 0..end) {
        var p = hooks[i]
        if (hold != null && i < near) {
          p = hold
        } else {
          val a = if (i in 1 until n) (hooks[i + 1].x - 2 * hooks[i].x + hooks[i - 1].x) / dt / dt else 0.0
          val pull = clamp(a / 70, 60.0)
          repeat(4) {
            v += (-55 * sin(f) - pull * cos(f) - 2.2 * v) * dt / 4
            f = clamp(f + v * dt / 4, 0.95)
          }
          if (hold != null) {
            val z = max(0.0, 1 - (i - near) / 9.0)
            p = Pt(p.x + (hold.x - hooks[near].x) * z, p.y + (hold.y - hooks[near].y) * z)
          }
        }
        swing.add(FlightFrame(p.x, p.y, -f * 57.3))
      }
      if (landing != null) {
        fall = Drop(swing[end], landing, (hooks[end].x - hooks[end - 1].x) / dt, badgeWidth, landingWidth)
      }
    }
    plane = frames
    badge = swing
    drop = fall
    pickupTime = if (hold == null) null else near * dt
  }

  /** 这一刻走过了全程的多少，画航迹用 */
  fun progress(t: Double) = curveEase(min(max(t / duration, 0.0), 1.0))
  fun planeAt(t: Double) = if (t >= 0 && t < duration) sample(plane, t) else null

  /** 奖章的位置、宽度，和要不要画细绳 */
  fun badgeAt(t: Double): BadgePose? {
    if (t < 0 || badge.isEmpty()) return null
    if (t < releaseTime) return BadgePose(sample(badge, t), badgeWidth, t >= (pickupTime ?: 0.0))
    val d = drop ?: return null
    if (t >= releaseTime + DROP) return null
    val u = (t - releaseTime) / DROP
    val h = u * u * (3 - 2 * u)
    val r = 1 - u
    return BadgePose(
      FlightFrame(
        d.from.x + (d.to.x - d.from.x) * h + d.vx * DROP * u * r * r * 0.6,
        d.from.y + (d.to.y - d.from.y) * u * u, d.from.degrees * r * r),
      d.startWidth + (d.endWidth - d.startWidth) * h, false)
  }

  private fun sample(list: List<FlightFrame>, t: Double): FlightFrame {
    val k = min(max(t / step, 0.0), (list.size - 1).toDouble())
    val i = min(k.toInt(), list.size - 2)
    val u = k - i
    val a = list[i]
    val b = list[i + 1]
    return FlightFrame(
      a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.degrees + (b.degrees - a.degrees) * u)
  }

  companion object {
    /** 松开后的下落 */
    const val DROP = 0.56

    /** c 是纸条中心，w 是画面宽 */
    fun takeoff(c: Pt, w: Double): Flight {
      val (x, y) = c
      return Flight(
        c,
        listOf(
          Cmd('C', x + 40, y + 64, w * 0.86, y + 56, w * 0.86, y - 36),
          Cmd('C', w * 0.86, y - 150, w * 0.4, y - 135, w * 0.45, y - 40),
          Cmd('C', w * 0.52, y + 52, w * 0.8, y - 50, w + 110, y - 250)),
        2.1, 92.0, Ease.TAKEOFF)
    }

    /** cat 是小猫在画面里的外框 */
    fun deliver(cat: Box, w: Double): Flight {
      val x = cat.x + cat.w * 0.507
      val y = cat.y - 64
      return Flight(
        Pt(-90.0, y - 130),
        listOf(
          Cmd('C', w * 0.1, y - 100, x - 110, y, x, y),
          Cmd('C', x + 110, y, w * 0.85, y - 70, w + 110, y - 170)),
        2.6, 104.0, Ease.DELIVER, 68.0, landing = Pt(x, cat.y + cat.h * 0.575), landingWidth = cat.w * 0.32)
    }

    /** h 是奖章上沿的挂点：小猫中线，小猫顶边往上 56 */
    fun pickup(h: Pt, w: Double): Flight {
      val (x, y) = h
      return Flight(
        Pt(-90.0, y - 130),
        listOf(
          Cmd('C', w * 0.05, y - 110, x - 110, y - 22, x, y - 22),
          Cmd('C', x + 110, y - 22, w * 0.82, y - 100, w + 130, y - 300)),
        2.4, 116.0, Ease.PICKUP, 83.0, hold = h)
    }
  }
}
