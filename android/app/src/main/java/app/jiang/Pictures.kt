// 不上屏的图：给奖牌屏幕的 240×240 JPEG，和「存成图片」。
package app.jiang

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import app.jiang.core.Award
import app.jiang.core.BadgeSpec
import app.jiang.core.Catalog
import app.jiang.core.Cmd
import app.jiang.core.Kind
import app.jiang.core.Pen
import app.jiang.core.Scene
import app.jiang.ui.Inker
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val medalBox = listOf(8.0, 46.0, 104.0, 108.0)

/** 全息版用纯黑底，黑的地方看起来是透明的；小方块版用米白。都带白边，不然黑底上看不清 */
suspend fun medalJpeg(spec: BadgeSpec, kind: Kind): ByteArray = withContext(Dispatchers.Default) {
  val bitmap = Bitmap.createBitmap(240, 240, Bitmap.Config.ARGB_8888)
  val canvas = Canvas(bitmap)
  canvas.drawColor(if (kind == Kind.HOLO) Color.BLACK else Color.parseColor("#faf6ec"))
  Inker(dark = false, fixedHalo = true)
    .render(canvas, Catalog.shared.medal(spec), medalBox, 24f, 18f, 192f, 199f)
  ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
}

/** 800×1000，永远是浅色 */
fun awardPicture(context: Context, award: Award): Bitmap {
  val bitmap = Bitmap.createBitmap(800, 1000, Bitmap.Config.ARGB_8888)
  val canvas = Canvas(bitmap)
  canvas.drawColor(Color.parseColor("#faf6ec"))
  val ink = Inker(dark = false)
  val frame = listOf(Cmd('M', 52, 60), Cmd('L', 748, 48), Cmd('L', 754, 944), Cmd('L', 58, 952), Cmd('L', 50, 80))
  ink.draw(canvas, Scene(frame, "@ink", Pen(4.0, 2.0, 2.5)))
  ink.render(canvas, Catalog.shared.medal(award.spec), medalBox, 170f, 130f, 460f, 478f)
  val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    typeface = context.resources.getFont(R.font.jiang_hand)
    color = Color.parseColor("#1e1b18")
    textAlign = Paint.Align.CENTER
  }
  fun line(text: String, size: Float, y: Float) {
    paint.textSize = size
    val w = paint.measureText(text)
    if (w > 665) paint.textSize = size * 665 / w
    canvas.drawText(text, 400f, y - (paint.ascent() + paint.descent()) / 2, paint)
  }
  line(award.name, 76f, 724f)
  line("讲奖", 34f, 870f)
  return bitmap
}
