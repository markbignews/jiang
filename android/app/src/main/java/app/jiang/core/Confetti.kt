// 得奖彩纸的路线。每片都由编号算出来，每次一样，和 iOS、固件逐片相同。不要换成随机数。
package app.jiang.core

import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

object Confetti {
  const val DURATION = 5.0
  /** 拉炮响的时刻，要和奖章升起对齐 */
  const val BANG = 0.42
  const val COUNT = 118
  enum class Kind { RECT, CURL, DOT, STAR }
  class Place(val x: Double, val y: Double, val age: Double)
  class Piece(
    val kind: Kind, val color: String, val size: Double, val spin: Double, val flip: Double,
    val phase: Double, val path: List<Place?>,  // 每秒 60 格；还没喷出来是 null
  )

  val pieces: List<Piece> by lazy { List(COUNT, ::make) }
  private val paper = listOf("#e2674a", "#f2b63c", "#7fb08a", "#6ea6cf", "#eba3ad", "#fff4dc")

  private fun make(i: Int): Piece {
    fun r(k: Int) = Pen.rnd(i * 9.7 + k)
    val side = if (i % 2 == 1) 1.0 else -1.0
    val angle = (-0.12 + r(1) * 1.02) * side
    val speed = 1.5 + r(2) * 2.5
    val late = r(3) * 0.09
    val kind = when {
      r(4) < 0.5 -> Kind.RECT
      r(4) < 0.68 -> Kind.CURL
      r(4) < 0.86 -> Kind.DOT
      else -> Kind.STAR
    }
    val drag = if (kind == Kind.CURL) 3.1 else 2.5 + r(5) * 0.9
    val fall = (if (kind == Kind.CURL) 0.24 else 0.27) + r(6) * 0.17
    val swing = 2.2 + r(7) * 2
    val shift = r(8) * 6
    var x = -side * 0.4
    var y = 0.31
    var vx = sin(angle) * speed
    var vy = -cos(angle) * speed
    val d = 1.0 / 60
    val path = List((DURATION * 60).toInt() + 1) { f ->
      val t = f / 60.0 - BANG - late
      if (t <= 0) null else {
        vx += -vx * drag * d
        vy += (fall * (1 + 2.2 * max(0.0, t - 2.3)) - vy) * drag * d
        x += (vx + sin(t * swing + shift) * 0.13 * min(1.0, t)) * d
        y += vy * d
        Place(x, y, t)
      }
    }
    return Piece(
      kind, paper[(r(9) * 6).toInt()], 0.026 + r(10) * 0.02, (r(11) - 0.5) * 9, 3 + r(12) * 6, r(13) * 6, path)
  }

  /** 最后半秒整体淡掉 */
  fun opacity(t: Double) = min(1.0, max(0.0, (DURATION - t) / 0.5))
}
