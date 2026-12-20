// 记录页和话筒。
package app.jiang.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import app.jiang.Diary
import app.jiang.Stage
import app.jiang.Target
import kotlinx.coroutines.delay
import kotlin.math.max

@Composable fun RecordPage(m: Diary, compact: Boolean, card: Spot) = BoxWithConstraints(Modifier.fillMaxWidth()) {
  val height = maxHeight
  // 这几个状态内容不会超出，关掉滚动，话筒按下去就不用等
  val fixed = m.stage == Stage.IDLE || m.stage == Stage.LISTENING || m.stage == Stage.SENT
  Column(
    Modifier.verticalScroll(rememberScrollState(), !fixed).fillMaxWidth().heightIn(min = height),
    if (m.stage == Stage.EDITING) Arrangement.Top else Arrangement.SpaceBetween, Alignment.CenterHorizontally,
  ) {
    Script("今天，说一句", 28, Modifier.padding(top = 6.dp))
    if (m.stage == Stage.EDITING) Editor(m) else {
      Box(Modifier.zIndex(3f).heightIn(min = 120.dp).padding(horizontal = 25.dp), Alignment.Center) { Paper(m, card) }
      Column(horizontalAlignment = Alignment.CenterHorizontally) {
        val resting = m.stage == Stage.CARD || m.stage == Stage.FOLD && m.mood.isEmpty()
        Cat(
          m.book.seed, if (compact) 88f else 112f, Modifier.zIndex(2f),
          mood = if (m.stage == Stage.LISTENING) "listen" else m.mood,
          tag = if (resting) m.card?.tag else null, interactive = m.voice == null)
        Mic(m, Target.NOTE, if (compact) 124.dp else 168.dp, Modifier.offset(y = (-15).dp))
        Script(
          m.prompt.ifEmpty { " " }, 17,
          Modifier.padding(top = if (compact) 0.dp else 15.dp, bottom = if (compact) 5.dp else 14.dp)
            .heightIn(min = 30.dp), align = TextAlign.Center)
      }
    }
  }
}

@Composable private fun Editor(m: Diary) {
  val focus = remember { FocusRequester() }
  val keyboard = LocalSoftwareKeyboardController.current
  // 进来就弹键盘。等输入框放好再要焦点，不然有时不生效
  LaunchedEffect(Unit) {
    delay(80)
    focus.requestFocus()
    keyboard?.show()
  }
  Column(
    Modifier.padding(horizontal = 34.dp).padding(top = 40.dp, bottom = 12.dp), Arrangement.spacedBy(20.dp),
    Alignment.CenterHorizontally,
  ) {
    Field(
      m.edit, { m.edit = it.take(800) }, "今天……", "今天说的话",
      Modifier.fillMaxWidth().ink(Edge.BOX, 2).padding(14.dp).focusRequester(focus), 19, minLines = 4, maxLines = 8)
    LabelButton("好了", primary = true) { m.finishEdit() }
  }
}

@Composable private fun Paper(m: Diary, card: Spot) = when (m.stage) {
  Stage.IDLE -> Script(if (m.full) " " else "说的话会匿名飞给陌生人", 15, color = "@g", align = TextAlign.Center)
  Stage.SENT -> Column(
    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val t = clock(running = !m.still)
    Plane(72, Modifier.offset { IntOffset(0, bob(t.doubleValue).roundToPx()) })
    Script("飞出去了", 21)
    Script("有人颁奖，它就飞回来", 15, color = "@g", align = TextAlign.Center)
  }
  Stage.EDITING -> {}
  else -> Slip(m, card)
}

/** 纸条：边说边出字，概括好以后停几秒，再折成飞机 */
@Composable private fun Slip(m: Diary, card: Spot) {
  val folding = m.stage == Stage.FOLD
  val carded = m.stage == Stage.CARD
  val t = clock(m.stage, m.hold)
  val elapsed = if (folding) t.doubleValue else 0.0  // 只有折的时候才每帧重组
  val showRaw by remember(m.stage, m.hold) {
    derivedStateOf { m.stage == Stage.CARD && m.hold == 4.0 && t.doubleValue < 0.9 && !m.still }
  }
  val text = when {
    m.stage == Stage.LISTENING -> m.sample
    (carded || folding) && !showRaw -> m.card?.line.orEmpty()
    else -> m.raw
  }
  Box(
    Modifier.spot(card).fold(if (folding) elapsed / 0.85 else 0.0)
      .widthIn(230.dp, 288.dp).heightIn(min = 102.dp).ink(Edge.BOX, 3)) {
    Column(
      Modifier.alpha(if (folding) max(0.0, 1 - elapsed / 0.26).toFloat() else 1f).widthIn(min = 230.dp)
        .padding(horizontal = 16.dp, vertical = 12.dp),
      Arrangement.spacedBy(2.dp)) {
      AnimatedContent(
        showRaw to (if (showRaw) m.raw else ""),
        transitionSpec = { (fadeIn(tween(250)) + scaleIn(tween(250), 0.8f)) togetherWith fadeOut(tween(250)) using null },
        contentKey = { it.first }, label = "card",
      ) { (raw, old) -> Script((if (raw) old else text).ifEmpty { " " }, 21) }
      Box(Modifier.align(Alignment.End).heightIn(min = 44.dp), Alignment.CenterEnd) {
        when {
          carded || folding -> LabelButton("改") { m.beginEdit() }
          m.stage == Stage.READING || m.stage == Stage.SUMMARIZING -> {
            val dots by remember { derivedStateOf { if (m.still) 3 else (t.doubleValue * 3).toInt() % 3 + 1 } }
            Script((if (m.stage == Stage.READING) "在认字" else "在概括") + "·".repeat(dots), 15)
          }
        }
      }
    }
    if (carded) {
      val line = paper("@b")
      // 剩多久飞走
      Spacer(
        Modifier.matchParentSize().padding(start = 18.dp, end = 18.dp, bottom = 5.dp)
          .graphicsLayer {
            scaleX = max(0.0, 1 - t.doubleValue / m.hold).toFloat()
            transformOrigin = TransformOrigin(0f, 1f)
          }.drawBehind { drawRect(line, Offset(0f, size.height - 2.dp.toPx()), Size(size.width, 2.dp.toPx())) })
    }
  }
}
// MARK: 话筒

@Composable fun Mic(m: Diary, target: Target, side: Dp, modifier: Modifier = Modifier) {
  val active = m.voice == target
  val enabled = if (target == Target.NOTE) m.canRecord else !m.busy
  val travel = if (side > 60.dp) 8.dp else 4.dp
  var touching by remember { mutableStateOf(false) }
  var held by remember { mutableStateOf(false) }
  var since by remember { mutableLongStateOf(0L) }
  // 点得再快，按下的样子也至少留 0.15 秒，看得清
  LaunchedEffect(touching, active) {
    if (!touching && !active && held) {
      delay((150 - (System.nanoTime() - since) / 1_000_000).coerceAtLeast(0))
      held = false
    }
  }
  val pressed = held || active
  // 按下不做过渡，立刻到底；松手才弹一下
  val y by animateDpAsState(
    if (pressed) travel else 0.dp, if (pressed || m.still) snap() else spring(0.65f, 815f), label = "mic")
  Box(
    modifier.size(side).alpha(if (enabled || held) 1f else 0.35f)
      .pointerInput(target) {
        awaitEachGesture {
          awaitFirstDown(requireUnconsumed = false).consume()
          val can = if (target == Target.NOTE) m.canRecord else !m.busy
          if (!can && !(target == Target.NOTE && m.full)) return@awaitEachGesture
          touching = true
          held = true
          since = System.nanoTime()
          if (can) m.press(target) else m.pressWhenFull()
          try {
            // 一直跟到手指离开。把移动都吃掉，页面就不会跟着滑
            while (true) {
              val event = awaitPointerEvent()
              event.changes.forEach { it.consume() }
              if (event.changes.none { it.pressed }) break
            }
          } finally {
            // 被系统打断（弹窗、来电）也会走到这里
            touching = false
            if (can && m.voice == target) m.release()
          }
        }
      }
      // 读屏打开时点一下开始，再点一下结束
      .clearAndSetSemantics {
        role = Role.Button
        contentDescription = when {
          target == Target.GIFT -> "颁奖词录音"
          m.full -> m.prompt
          else -> "按住说话"
        }
        onClick {
          when {
            active -> m.release()
            enabled -> m.press(target)
            target == Target.NOTE -> m.pressWhenFull()
          }
          true
        }
      },
    contentAlignment = Alignment.Center,
  ) {
    // 按钮有厚度：平时露出底边，按下去整块压到底、变色
    Spacer(Modifier.offset(y = travel).size(side).ink(Edge.ROUND, 6, true))
    Box(Modifier.offset { IntOffset(0, y.roundToPx()) }.size(side).ink(Edge.ROUND, 5, pressed), Alignment.Center) {
      Sketch(library.art.mic, Modifier.size(side * 0.595f, side * 0.774f), controls = true)
    }
    if (active && target == Target.NOTE && m.hearing) {
      val t = clock(running = !m.still)
      val frame by remember { derivedStateOf { (t.doubleValue / 0.15).toInt() % 12 } }
      val dark = LocalDark.current
      val ink = remember(dark) { Inker(dark) }
      Canvas(Modifier.requiredSize(side * 1.55f)) {
        sketch { c ->
          c.translate(size.width / density / 2, size.height / density / 2)
          c.scale(side.value / 168, side.value / 168)
          waves(c, ink, m.level, frame)
        }
      }
    }
  }
}
