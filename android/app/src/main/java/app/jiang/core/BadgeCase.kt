// 实体奖牌里放的奖章：选哪几枚、怎么打包、怎么分包。协议见 docs/HARDWARE.md，固件不用改。
package app.jiang.core

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

enum class Kind(val label: String, val model: String, val product: String) {
  HOLO("全息版", "holo", "7A100011-6B36-4D47-A531-6CF3E591A100"),
  NANO("小方块版", "nano", "7A100012-6B36-4D47-A531-6CF3E591A100");
  companion object {
    fun of(model: String?) = entries.firstOrNull { it.model == model } ?: HOLO
  }
}

class MedalTrouble(message: String) : Exception(message)

object BadgeCase {
  const val ROOM = 10
  /** 每帧都写这个值，固件就当成奖章集：不轮播，摇一下换一枚 */
  private const val STAY = 65535

  /** 戴着的排最前，其余保持原顺序（本来就是最新在前），最多 10 枚 */
  fun shelf(badges: List<Award>) = badges.sortedByDescending { it.worn }.take(ROOM)

  /** HCA1，小端。一枚也这样打包 */
  fun packed(frames: List<ByteArray>): ByteArray {
    val total = 12 + frames.sumOf { 6 + it.size }
    if (frames.size !in 1..120 || total > 1_048_576) throw MedalTrouble("bad file")
    val d = ByteBuffer.allocate(total).order(ByteOrder.LITTLE_ENDIAN)
    d.put("HCA1".toByteArray()).putShort(frames.size.toShort()).putShort(0).putInt(total)
    for (f in frames) {
      if (!isBaselineJpeg(f)) throw MedalTrouble("bad file")
      d.putShort(STAY.toShort()).putInt(f.size).put(f)
    }
    return d.array()
  }

  /** 固件只会解 Baseline JPEG，并且要正好是 240×240 */
  fun isBaselineJpeg(b: ByteArray): Boolean {
    fun at(i: Int) = b[i].toInt() and 255
    if (b.size <= 4 || at(0) != 0xFF || at(1) != 0xD8 || at(b.size - 2) != 0xFF || at(b.size - 1) != 0xD9) return false
    var p = 2
    while (p + 8 < b.size && at(p) == 0xFF) {
      when (at(p + 1)) {
        0xC0 -> return at(p + 5) * 256 + at(p + 6) == 240 && at(p + 7) * 256 + at(p + 8) == 240
        0xC1, 0xC2, 0xDA -> return false
      }
      p += 2 + at(p + 2) * 256 + at(p + 3)
    }
    return false
  }

  /** IEEE CRC32，8 位小写十六进制。"123456789" 是 cbf43926 */
  fun crc32(d: ByteArray) = CRC32().apply { update(d) }.value.toString(16).padStart(8, '0')
}

/** 传输要用到的四件事。真机由 MedalLink 实现，测试里用假的 */
interface MedalWire {
  /** 发一条命令，等一行回复；回复是 ERR 就抛错 */
  suspend fun send(text: String, timeout: Long = 3000): String
  suspend fun write(data: ByteArray)
  fun resetProgress()
  /** 等到设备说收满 bytes 字节 */
  suspend fun waitProgress(bytes: Int, timeout: Long)
}

/** 每 8192 字节停下来等一次确认；窗口最后一包要截短，不能跨过边界，否则会互相等死 */
suspend fun MedalWire.upload(file: ByteArray, maxPacket: Int) {
  resetProgress()
  val ready = send("START_ANIM ${file.size} ${BadgeCase.crc32(file)}", 5000).split(" ")
  try {
    val limit = ready.getOrNull(1)?.toIntOrNull()
    if (ready[0] != "READY" || limit == null) throw MedalTrouble("refused")
    val size = max(1, min(min(limit, maxPacket), 500))
    var at = 0
    while (at < file.size) {
      val edge = min(file.size, at + 8192)
      while (at < edge) {
        val next = min(edge, at + size)
        write(file.copyOfRange(at, next))
        at = next
      }
      waitProgress(edge, 15_000)
    }
    if (!send("END", 45_000).startsWith("OK ANIM")) throw MedalTrouble("refused")
  } catch (e: Exception) {
    // 设备收到后丢掉这次的，旧的还在
    if (e !is kotlinx.coroutines.CancellationException) runCatching { send("ABORT") }
    throw e
  }
}

/** 设置里设备图的演示：每 4 秒自己摇 0.6 秒，摇到 0.48 秒换下一枚 */
class CubePose(val index: Int, val dx: Double, val degrees: Double, val lift: Double, val fade: Double) {
  companion object {
    private fun smooth(x: Double) = min(1.0, max(0.0, x)).let { it * it * (3 - 2 * it) }
    private val keys = listOf(0, -1, 1, -1, 1, 0)

    fun at(t: Double, count: Int, still: Boolean): CubePose {
      val turn = if (count > 1) (t / 4).toInt() else 0
      val part = t - turn * 4
      val swap = if (still) 0.0 else 0.48
      val index = if (count > 1 && turn > 0) (turn - if (part < swap) 1 else 0) % count else 0
      if (still) return CubePose(index, 0.0, 0.0, 0.0, 1.0)
      // 浮动：2 到 −4，单程 3.4 秒
      val leg = t / 3.4 % 2
      val lift = 2 - 6 * smooth(1 - abs(leg - 1))
      if (turn == 0) return CubePose(index, 0.0, 0.0, lift, 1.0)
      var v = 0.0
      if (part < 0.6) {
        val x = part / 0.12
        val i = min(4, x.toInt())
        v = keys[i] + (keys[i + 1] - keys[i]) * smooth(x - i)
      }
      return CubePose(index, 9 * v, 5 * v, lift, if (part >= swap) min(1.0, (part - swap) / 0.5) else 1.0)
    }
  }
}
