// 陌生人、奖品柜、得奖、颁奖。
package app.jiang.ui

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.jiang.Buzz
import app.jiang.Diary
import app.jiang.Panel
import app.jiang.Target
import app.jiang.core.Award
import app.jiang.core.Confetti
import app.jiang.core.Flight
import app.jiang.core.Pt
import kotlin.math.min
import kotlinx.coroutines.delay

// MARK: 陌生人

@Composable fun StrangersPage(m: Diary) = Fit(alignment = Alignment.TopStart) {
  Column(Modifier.fillMaxWidth().padding(horizontal = 34.dp, vertical = 8.dp), Arrangement.spacedBy(14.dp)) {
    Script("有人说", 28, Modifier.padding(bottom = 12.dp))
    if (m.batch.isEmpty()) Script("现在没有人在等奖章", 16, Modifier.padding(top = 18.dp))
    m.batch.forEachIndexed { i, f ->
      if (i > 0) Rule()
      val a = m.book.given[f.id]
      Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.End) {
        Row(
          if (a == null) Modifier.press { m.give(f) } else Modifier, Arrangement.spacedBy(16.dp),
          Alignment.CenterVertically,
        ) {
          Cat(
            f.seed, 82f, mood = if (m.happyEntry == f.id) "happy" else "", tag = if (a == null) f.tag else null,
            badge = a?.spec, interactive = a != null)
          Script(f.line, 20, Modifier.weight(1f))
        }
        if (a != null) Script(a.name, 17, Modifier.heightIn(min = 44.dp), "@b")
        else LabelButton("颁个奖") { m.give(f) }
      }
    }
    if (m.hasMore) LabelButton("换一批", Modifier.align(Alignment.CenterHorizontally)) { m.fill(next = true) }
  }
}

// MARK: 奖品柜

@OptIn(ExperimentalFoundationApi::class)
@Composable fun ShelfPage(m: Diary) = LazyVerticalGrid(
  GridCells.Fixed(3), Modifier.fillMaxSize(),
  contentPadding = PaddingValues(horizontal = 34.dp, vertical = 8.dp),
  verticalArrangement = Arrangement.spacedBy(22.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
) {
  item(span = { GridItemSpan(maxLineSpan) }) {
    Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(12.dp)) {
      Script("我的奖项", 28)
      Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Cat(m.book.seed, 140f, mood = m.mood, badge = m.book.badges.firstOrNull()?.spec)
        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
          Row(
            Modifier.press("改名") { m.present(Panel.Rename) }.heightIn(min = 44.dp),
            Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
          ) {
            Script(m.book.name, 24)
            Mark("pencil", 22)
          }
          Script("${m.book.badges.size} 枚", 16, color = "@s")
        }
      }
      if (m.book.badges.isEmpty()) Script("还没有")
    }
  }
  items(m.book.badges, key = { it.id }) { a ->
    Column(
      Modifier.combinedClickable(
        remember { MutableInteractionSource() }, null, role = Role.Button, onLongClickLabel = "存成图片",
        onLongClick = { m.export(a) }) { m.present(Panel.Prize(a, false)) },
      Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally,
    ) {
      Medal(a.spec)
      Script(a.name, 16, align = TextAlign.Center)
    }
  }
}

// MARK: 得奖

@Composable fun AwardPage(m: Diary, award: Award, fresh: Boolean) {
  val spot = remember { Spot() }
  var phase by remember { mutableIntStateOf(0) }
  var reveal by remember { mutableStateOf(false) }
  var completed by remember { mutableStateOf(false) }
  var confetti by remember { mutableStateOf(false) }
  val playing = fresh && !m.still && !completed
  val visible = !playing || reveal
  val shown by animateFloatAsState(if (visible) 1f else 0f, if (m.still) snap() else tween(500), label = "award")
  Fit(Modifier.safe(), scroll = visible) {
    Column(Modifier.padding(vertical = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
      Box(
        Modifier.padding(bottom = if (fresh) 12.dp else 9.dp).size(176.dp, if (fresh) 184.dp else 144.dp),
        Alignment.Center,
      ) { if (visible) Turnable(award, Modifier.scale(if (fresh) 1f else 0.78f)) { m.host?.buzz(Buzz.LIGHT) } }
      Cat(
        m.book.seed, if (fresh) 130f else 101.4f, Modifier.spot(spot),
        mood = if (!playing) "" else if (phase == 0) "listen" else if (phase == 1) "catch" else "happy",
        tag = if (playing) null else award.tag, badge = if (playing && phase == 2) award.spec else null,
        interactive = !playing)
      Column(
        Modifier.padding(top = 14.dp).alpha(shown).then(if (visible) Modifier else Modifier.clearAndSetSemantics {}),
        Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally,
      ) {
        Script(award.name, 34, Modifier.padding(horizontal = 20.dp), align = TextAlign.Center)
        Script(award.date, 15, color = "@g")
        award.cite?.takeIf { it.isNotEmpty() }?.let {
          Script(it, 18, Modifier.padding(horizontal = 34.dp), align = TextAlign.Center)
        }
        val line = award.line
        if (!fresh && line != null) {
          Column(Modifier.fillMaxWidth().padding(horizontal = 34.dp), Arrangement.spacedBy(10.dp)) {
            Rule()
            Script(line, 20)
            award.raw?.let { Script(it, 16, color = "@s") }
          }
        }
        LabelButton(if (fresh) "戴上" else "收好", primary = true, enabled = visible) { m.finishAward(award, fresh) }
        LabelButton("存成图片", enabled = visible) { m.export(award) }
      }
    }
  }
  val cat = spot.frame
  if (playing && cat != null) {
    val width = screenWidth()
    // 只按第一次量到的位置算，中途不换航线
    val place = remember { cat }
    val flight = remember { Flight.deliver(place, width) }
    val land = flight.releaseTime + Flight.DROP
    val t = clock()
    LaunchedEffect(Unit) {
      val start = System.nanoTime()
      suspend fun step(at: Double) = delay((at * 1000 - (System.nanoTime() - start) / 1e6).toLong().coerceAtLeast(0))
      step(0.8)
      phase = 1
      step(land)
      phase = 2
      m.host?.buzz(Buzz.LIGHT)
      step(land + 0.58)
      confetti = true
      step(land + 1)
      phase = 3
      step(land + 2.6)
      reveal = true
      step(land + 3)
      completed = true
    }
    Airborne(flight, award) { t.doubleValue }
    if (phase == 3 && !reveal) RisingAward(award, place) { t.doubleValue - land - 1 }
  }
  if (confetti && !m.still) {
    ConfettiLayer()
    LaunchedEffect(Unit) {
      delay((Confetti.DURATION * 1000).toLong())
      confetti = false
    }
  }
}

// MARK: 颁奖

@OptIn(ExperimentalLayoutApi::class)
@Composable fun GiftSheet(m: Diary) {
  val f = m.draft.friend
  val free = !m.busy && m.voice == null
  val title = remember { FocusRequester() }
  Fit(Modifier.safe(), Alignment.BottomCenter) {
    Box(Modifier.fillMaxWidth().background(paper("@p"))) {
      Column(
        Modifier.padding(horizontal = 28.dp, vertical = 22.dp), Arrangement.spacedBy(12.dp),
        Alignment.CenterHorizontally,
      ) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
          Medal(m.draft.spec, 92)
          Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Script(f.line, 20, Modifier.padding(end = 32.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
              LabelButton("换一枚", enabled = free) { if (m.draft.title.isEmpty()) title.requestFocus() else m.redraw() }
              Spacer(Modifier.weight(1f))
              Cat(m.book.seed, 68f, mood = if (m.voice == Target.GIFT) "listen" else "", tag = f.tag)
            }
          }
        }
        if (f.raw != f.line) {
          Script(f.raw, 16, Modifier.fillMaxWidth().heightIn(max = 112.dp).verticalScroll(rememberScrollState()))
        }
        FlowRow(
          Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(7.dp),
          verticalArrangement = Arrangement.spacedBy(7.dp)) {
          for (choice in f.choices + "") {
            val on = m.draft.choice == choice
            Box(
              Modifier.press(enabled = free, on = on) { m.draft = m.draft.named(choice) }.ink(Edge.SOFT, 2, on)
                .heightIn(min = 44.dp).padding(horizontal = 9.dp),
              Alignment.Center,
            ) { Script(choice.ifEmpty { "自己起名" }, 16) }
          }
        }
        if (m.draft.choice.isEmpty()) {
          Field(
            m.draft.custom, { m.draft = m.draft.named("", it) }, "奖项名", "奖项名",
            Modifier.fillMaxWidth().ink(Edge.BOX).padding(12.dp).focusRequester(title), enabled = free)
        }
        Row(
          Modifier.fillMaxWidth().ink(Edge.BOX, 4).padding(10.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
          Field(
            m.draft.words, { m.draft = m.draft.copy(words = it.take(120)) }, "写一句，或按住说", "颁奖词",
            Modifier.weight(1f), minLines = 3, maxLines = 6, enabled = free)
          Mic(m, Target.GIFT, 50.dp)
        }
        LabelButton("颁出去", primary = true, enabled = m.canSend) { m.send() }
      }
      CloseButton(m, Modifier.align(Alignment.TopEnd))
    }
  }
}

private val springy = CubicBezierEasing(0.3f, 1.5f, 0.5f, 1f)

/** 小猫举起奖章，纸飞机来取走 */
@Composable fun Sending(m: Diary, award: Award) {
  val spot = remember { Spot() }
  val t = clock(running = !m.still)
  var up by remember { mutableStateOf(false) }
  var picked by remember { mutableStateOf(false) }
  Fit(Modifier.safe()) {
    Column(
      Modifier.padding(top = 110.dp), Arrangement.spacedBy(26.dp), Alignment.CenterHorizontally,
    ) {
      Cat(
        m.book.seed, 210f, Modifier.spot(spot), mood = if (m.still || !up) "" else if (picked) "happy" else "catch",
        tag = award.tag, interactive = false)
      Script(award.name, 25, Modifier.padding(horizontal = 20.dp), align = TextAlign.Center)
    }
  }
  val cat = spot.frame ?: return
  val width = screenWidth()
  val flight = remember { Flight.pickup(Pt(cat.midX, cat.y - 56), width) }
  LaunchedEffect(Unit) {
    if (m.still) return@LaunchedEffect
    delay(1300)
    up = true
    delay(1000 + ((flight.pickupTime ?: 0.0) * 1000).toLong())
    picked = true
    m.host?.buzz(Buzz.LIGHT)
  }
  val dark = LocalDark.current
  val ink = remember(dark) { Inker(dark) }
  Canvas(Modifier.fillMaxSize()) {
    val now = t.doubleValue
    if (!m.still && (now < 1.3 || now >= 2.3)) return@Canvas
    val lift = if (m.still) 1f else springy.transform(min(1.0, (now - 1.3) / 0.6).toFloat())
    val k = 0.2f + lift * 0.8f
    val w = 72f
    val h = w * 108 / 104
    sketch { c ->
      // 从底边放大
      c.translate(cat.midX.toFloat(), (cat.y + 3.4).toFloat() + 120 * (1 - lift) + h / 2)
      c.scale(k, k)
      ink.render(
        c, medalScene(award.spec), medalBox, -w / 2, -h, w, h,
        if (m.still) 1f else min(1.0, (now - 1.3) / 0.24).toFloat())
    }
  }
  if (!m.still) Airborne(flight, award) { t.doubleValue - 2.3 }
}
