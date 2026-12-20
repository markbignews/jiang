// 最外层：起名、三个页面、底栏、提示、纸纹。
package app.jiang.ui

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.BlendMode
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import app.jiang.Diary
import app.jiang.Look
import app.jiang.Page
import app.jiang.Panel
import app.jiang.Stage
import app.jiang.core.CatNames
import app.jiang.core.Pen

@Composable fun Root(m: Diary, bars: (dark: Boolean) -> Unit) {
  val dark = when (m.look) {
    Look.AUTO -> isSystemInDarkTheme()
    Look.LIGHT -> false
    Look.DARK -> true
  }
  LaunchedEffect(dark) { bars(dark) }
  CompositionLocalProvider(LocalDark provides dark, LocalStill provides m.still) {
    Box(Modifier.fillMaxSize().background(paper("@p"))) {
      BackHandler(m.canGoBack) { m.goBack() }
      if (m.book.name.isEmpty()) Naming(m) else {
        val panel = m.panel
        // 弹层打开时，底下的页面不念给读屏听
        Home(m, if (panel == null) Modifier else Modifier.clearAndSetSemantics {})
        if (panel != null) Panels(m, panel)
      }
      if (m.toast.isNotEmpty()) {
        Script(
          m.toast, 16,
          Modifier.align(Alignment.TopCenter).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Vertical))
            .padding(16.dp).semantics { liveRegion = LiveRegionMode.Polite }.ink(Edge.BOX)
            .padding(horizontal = 20.dp, vertical = 12.dp))
      }
      Grain()
    }
  }
}

/** 一层很淡的纸纹 */
@Composable private fun Grain() {
  val tile = remember {
    val pixels = IntArray(180 * 180) {
      val v = (Pen.rnd(it.toDouble()) * 255).toInt()
      (255 shl 24) or (v shl 16) or (v shl 8) or v
    }
    Bitmap.createBitmap(pixels, 180, 180, Bitmap.Config.ARGB_8888)
  }
  Spacer(
    Modifier.fillMaxSize().drawWithCache {
      val paint = Paint().apply {
        shader = BitmapShader(tile, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
          .apply { setLocalMatrix(Matrix().apply { setScale(density, density) }) }
        isFilterBitmap = false
        blendMode = BlendMode.SOFT_LIGHT
        alpha = 23
      }
      onDrawBehind { drawIntoCanvas { it.nativeCanvas.drawRect(0f, 0f, size.width, size.height, paint) } }
    })
}

/** 放得下就居中（或靠边），放不下就能滚 */
@Composable fun Fit(
  modifier: Modifier = Modifier, alignment: Alignment = Alignment.Center, scroll: Boolean = true,
  content: @Composable BoxScope.() -> Unit,
) = BoxWithConstraints(modifier.fillMaxSize()) {
  Box(
    Modifier.verticalScroll(rememberScrollState(), scroll).fillMaxWidth().heightIn(min = maxHeight),
    contentAlignment = alignment, content = content)
}

// MARK: 起名

@Composable private fun Naming(m: Diary) = Fit(Modifier.windowInsetsPadding(WindowInsets.safeDrawing)) {
  Column(
    Modifier.padding(vertical = 30.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally,
  ) {
    Cat(m.book.seed, 210f, mood = if (m.naming) "happy" else "")
    CatPicker(m)
    Script("给它起个名字", 28, align = TextAlign.Center)
    NameField(m, Modifier.padding(horizontal = 34.dp))
    LabelButton("就叫这个", Modifier.padding(top = 14.dp), primary = true) { m.nameCat() }
  }
}

/** 一排小猫，左右滑，点哪只就是哪只。先随机选中一只，不挑也能往下走 */
@Composable private fun CatPicker(m: Diary) {
  val row = rememberLazyListState((CatNames.choices.indexOf(m.book.seed) - 1).coerceAtLeast(0))
  LazyRow(
    Modifier.fillMaxWidth(), row, PaddingValues(horizontal = 34.dp, vertical = 4.dp),
    horizontalArrangement = Arrangement.spacedBy(8.dp), userScrollEnabled = !m.naming,
  ) {
    items(CatNames.choices) { i ->
      val on = m.book.seed == i
      Box(Modifier.press(CatNames.of(i), !m.naming, on) { m.choose(i) }.ink(Edge.SOFT, i, on).padding(8.dp)) {
        Sketch(library.cats[i], Modifier.size(56.dp, 62.7.dp), listOf(0.0, 0.0, 150.0, 168.0))
      }
    }
  }
}

@Composable fun NameField(m: Diary, modifier: Modifier = Modifier) = Box(
  modifier.fillMaxWidth().ink(Edge.BOX, 4).heightIn(min = 46.dp).padding(horizontal = 10.dp, vertical = 8.dp),
  contentAlignment = Alignment.Center,
) {
  Field(
    m.name, { m.name = it.take(8) }, CatNames.of(m.book.seed), "给小猫起个名字", Modifier.fillMaxWidth(), 19,
    TextAlign.Center, keyboard = KeyboardOptions(imeAction = ImeAction.Done),
    actions = KeyboardActions(onDone = { m.nameCat() }))
}

// MARK: 主页

@Composable private fun Home(m: Diary, modifier: Modifier) {
  val card = remember { Spot() }
  val bars = WindowInsets.systemBars.union(WindowInsets.displayCutout)
  // 只有在改字的时候才给键盘让位；颁奖弹层里的键盘不该推动底下的页面
  val insets = (if (m.stage == Stage.EDITING && m.panel == null) bars.union(WindowInsets.ime) else bars)
  val bottom = maxOf(20.dp, WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding())
  val dock = m.stage != Stage.EDITING
  Box(modifier.fillMaxSize()) {
    BoxWithConstraints(
      Modifier.fillMaxSize().windowInsetsPadding(
        if (dock) insets.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Top) else insets),
    ) {
      val h = if (dock) maxHeight - bottom else maxHeight
      Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(
          Modifier.fillMaxWidth().padding(horizontal = 26.dp).padding(top = if (h < 650.dp) 6.dp else 16.dp),
          Arrangement.spacedBy(10.dp),
        ) {
          val shelf = m.page == Page.SHELF
          Tool(if (shelf) "back" else "gear", if (shelf) "返回" else "设置") {
            if (shelf) m.navigate(m.home) else m.present(Panel.Settings)
          }
          Spacer(Modifier.weight(1f))
          val pop by animateFloatAsState(
            if (m.arriving && !m.still) 1f else 0f, spring(stiffness = 440f), label = "arriving")
          Box(
            Modifier.graphicsLayer {
              scaleX = 1 + 0.2f * pop
              scaleY = 1 + 0.2f * pop
              rotationZ = -8 * pop
            }) {
            Tool("plane", "纸飞机") { m.present(Panel.Planes) }
            if (m.book.planes.isNotEmpty()) {
              Spacer(Modifier.align(Alignment.TopEnd).padding(5.dp).size(6.dp).background(paper("@dot"), CircleShape))
            }
          }
          Tool("medal", "我的奖项", shelf) { m.navigate(Page.SHELF) }
        }
        Box(Modifier.weight(1f).fillMaxWidth().padding(top = 10.dp)) {
          when (m.page) {
            Page.RECORD -> RecordPage(m, h < 700.dp, card)
            Page.STRANGERS -> StrangersPage(m)
            Page.SHELF -> ShelfPage(m)
          }
        }
        if (dock) Dock(m, Modifier.padding(top = 18.dp, bottom = bottom))
      }
    }
    // 起飞要飞出页面边缘，所以画在最外层
    if (m.page == Page.RECORD && m.stage == Stage.FOLD) Takeoff(card)
  }
}

@Composable private fun Tool(icon: String, name: String, on: Boolean? = null, action: () -> Unit) = Box(
  Modifier.press(name, on = on, action = action).ink(Edge.SOFT, 3, on == true).size(46.dp),
  contentAlignment = Alignment.Center,
) { Mark(icon) }

@Composable private fun Dock(m: Diary, modifier: Modifier) =
  Box(modifier.ink(Edge.PILL, 7).size(176.dp, 62.dp).padding(6.dp)) {
    val x by animateDpAsState(
      if (m.home == Page.RECORD) 0.dp else 82.dp,
      if (m.still) snap() else spring(0.82f, 385f), label = "dock")
    Spacer(Modifier.offset { IntOffset(x.roundToPx(), 0) }.size(82.dp, 50.dp).ink(Edge.PILL, 1, true))
    Row {
      for ((page, icon, name) in listOf(
        Triple(Page.RECORD, "pencil", "记录"), Triple(Page.STRANGERS, "friends", "颁个奖"))) {
        Box(
          Modifier.press(name, on = m.home == page) { m.navigate(page) }.size(82.dp, 50.dp),
          contentAlignment = Alignment.Center,
        ) { Mark(icon, 34) }
      }
    }
  }
