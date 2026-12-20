// 盖在页面上的东西：设置、模型、纸飞机、靠近奖牌、小窗。
package app.jiang.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.jiang.Diary
import app.jiang.Look
import app.jiang.MedalLink.State
import app.jiang.Panel
import app.jiang.core.BadgeCase
import app.jiang.core.Endpoint
import app.jiang.core.Kind
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable fun Modifier.safe() = windowInsetsPadding(WindowInsets.safeDrawing)

@Composable fun Panels(m: Diary, panel: Panel) {
  val veil = if (!panel.veiled) 1f else if (LocalDark.current) 0.91f else 0.85f
  Box(
    Modifier.fillMaxSize().semantics {
      isTraversalGroup = true
      paneTitle = "弹层"
    }.pointerInput(Unit) {  // 空的也有用：点在空白处不会漏到底下的页面
    }.background(paper("@p").copy(alpha = veil))) {
    when (panel) {
      Panel.Settings -> Settings(m)
      Panel.ModelKeys -> ModelPage(m)
      Panel.Planes -> Box(Modifier.safe()) {
        Fit(alignment = Alignment.TopCenter) {
          PlaneStatus(m, false, Modifier.padding(horizontal = 30.dp).padding(top = 115.dp, bottom = 30.dp))
        }
        Back(m)
      }
      is Panel.Near -> key(panel.id) { Approach(m, panel.id) }
      is Panel.Prize -> key(panel.award.id) { AwardPage(m, panel.award, panel.fresh) }
      is Panel.Send -> Sending(m, panel.award)
      Panel.Give -> {
        // 从底边滑上来
        val up = remember { Animatable(if (m.still) 0f else 1f) }
        LaunchedEffect(Unit) { up.animateTo(0f, tween(300, easing = EaseOut)) }
        Box(Modifier.graphicsLayer { translationY = size.height * up.value }) { GiftSheet(m) }
      }
      else -> Fit(Modifier.safe()) { Dialog(m, panel) }
    }
  }
}

@Composable private fun Back(m: Diary) =
  LabelButton("返回", Modifier.padding(start = 22.dp, top = 16.dp)) { m.dismiss() }

@Composable fun CloseButton(m: Diary, modifier: Modifier = Modifier) = Box(
  modifier.padding(6.dp).press("关闭") { m.dismiss() }.ink().size(44.dp), Alignment.Center,
) { Mark("x", 20) }

/** 一排选项，放不下就换行 */
@OptIn(ExperimentalLayoutApi::class)
@Composable private fun <T> Choices(options: List<Pair<String, T>>, now: T?, pick: (T) -> Unit) = FlowRow(
  horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp),
) { for ((name, value) in options) LabelButton(name, on = value == now) { pick(value) } }

// MARK: 设置

@Composable private fun Settings(m: Diary) = Fit(Modifier.safe(), Alignment.TopStart) {
  Column(Modifier.fillMaxWidth().padding(bottom = 30.dp), Arrangement.spacedBy(18.dp)) {
    Back(m)
    Column(Modifier.padding(horizontal = 34.dp), Arrangement.spacedBy(15.dp)) {
      Script("设置", 28)
      Rule()
      Script("外观")
      Choices(Look.entries.map { it.label to it }, m.look) { m.appearance(it) }
      Rule()
      Script("硬件")
      Hardware(m)
      Rule()
      Script("模型")
      fun source(e: Endpoint) = if (e.ready) "自己的 Key" else "后端"
      Script("语音输入 / " + source(m.models.voice))
      Script("分析 / " + source(m.models.text))
      LabelButton("填 API Key") { m.swap(Panel.ModelKeys) }
      Rule()
      Script("演示")
      Choices(listOf("关" to false, "开" to true), m.demo) { m.switchDemo(it) }
      Script("今天还能说 ${m.book.left} 句")
      LabelButton("还原额度") { m.restoreDay() }
      Rule()
      Box(Modifier.press { m.swap(Panel.Reset) }.heightIn(min = 44.dp), Alignment.CenterStart) { Script("从头开始") }
    }
  }
}

@Composable private fun ColumnScope.Hardware(m: Diary) {
  val medal = m.medal
  val specs = remember(m.book.badges) {
    BadgeCase.shelf(m.book.badges).map { it.spec }.ifEmpty { listOf(library.spec("小事做成奖", "小事")) }
  }
  if (medal.state == State.NONE) {
    // 还没配对：两款并排，一样大
    Row(Modifier.align(Alignment.CenterHorizontally), Arrangement.spacedBy(14.dp)) {
      for (kind in Kind.entries) {
        Column(Modifier.weight(1f, fill = false), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
          Device(kind, specs, 144)
          Script(kind.label)
        }
      }
    }
    LabelButton("添加硬件", primary = true) { m.pair() }
    return
  }
  Device(medal.kind, specs, 206, medal.state != State.ON, Modifier.align(Alignment.CenterHorizontally))
  if (medal.devices.size > 1) {
    Choices(medal.devices.map { medal.label(it) to it.mac }, medal.current) { medal.choose(it) }
  }
  val name = medal.kind.label
  Script(
    name + when (medal.state) {
      State.LINKING -> " / 正在连接"
      State.AWAY -> " / 不在身边"
      else -> if (medal.loading) " / 正在放奖章" else if (medal.storedCount == 0) " / 已连接" else " / 已放 ${medal.storedCount} 枚"
    })
  if (medal.state == State.AWAY) LabelButton("再连一次") { medal.retryNow() }
  LabelButton("取消配对") { m.swap(Panel.Unpair) }
  if (medal.state == State.ON) {
    Script("亮度")
    Choices(listOf("暗" to 30, "正常" to 70, "亮" to 100), medal.info?.bl) { m.changeMedal { medal.brightness(it) } }
    Script("自动熄屏")
    Choices(listOf("1 分钟" to 60, "5 分钟" to 300, "常亮" to 0), medal.info?.sleep) {
      m.changeMedal { medal.sleepAfter(it) }
    }
    Script("画面方向")
    LabelButton("转一下") { m.changeMedal { medal.turn() } }
  }
  LabelButton("添加硬件") { m.pair() }
}

// MARK: 模型

/** 语音输入和分析各接一个 OpenAI 格式的模型。填了 Key 的手机直接调，没填的走后端 */
@Composable private fun ModelPage(m: Diary) {
  var voice by remember { mutableStateOf(m.models.voice) }
  var text by remember { mutableStateOf(m.models.text) }
  var voiceResult by remember { mutableStateOf("") }
  var textResult by remember { mutableStateOf("") }
  var busy by remember { mutableStateOf(false) }
  val scope = rememberCoroutineScope()
  fun save() {
    val new = m.models.copy(voice = voice, text = text).cleaned()
    if (listOf(new.voice, new.text).any { it.ready && !it.safe }) return m.notify("地址要以 https:// 开头")
    voice = new.voice
    text = new.text
    voiceResult = ""
    textResult = ""
    busy = true
    scope.launch {
      try {
        m.saveModels(new) { v, t ->
          if (v != null) voiceResult = v
          if (t != null) textResult = t
        }
      } finally {
        busy = false
      }
    }
  }
  Fit(Modifier.safe(), Alignment.TopStart) {
    Column(Modifier.fillMaxWidth().padding(bottom = 30.dp), Arrangement.spacedBy(18.dp)) {
      Back(m)
      Column(Modifier.padding(horizontal = 34.dp), Arrangement.spacedBy(12.dp)) {
        Script("模型", 28)
        Rule()
        Section("语音输入", voice, Endpoint.voiceModel(voice.base), voiceResult, 2) { voice = it }
        Rule()
        Section("分析", text, Endpoint.textModel(text.base), textResult, 5) { text = it }
        LabelButton(
          if (busy) "正在试" else "存好并试一下",
          Modifier.padding(vertical = 14.dp).align(Alignment.CenterHorizontally), primary = true, enabled = !busy) { save() }
      }
    }
  }
}

@Composable private fun Section(
  title: String, ep: Endpoint, model: String, result: String, seed: Int, change: (Endpoint) -> Unit,
) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
  Row(verticalAlignment = Alignment.CenterVertically) {
    Script(title)
    Spacer(Modifier.weight(1f))
    Script(result, 15)
  }
  Line(ep.base, Endpoint.OPENAI, title + "地址", seed, KeyboardType.Uri) { change(ep.copy(base = it)) }
  Line(ep.key, "API Key", "$title API Key", seed + 1, KeyboardType.Password) { change(ep.copy(key = it)) }
  Line(ep.model, model, title + "模型名", seed + 2, KeyboardType.Ascii) { change(ep.copy(model = it)) }
}

@Composable private fun Line(
  value: String, hint: String, label: String, seed: Int, type: KeyboardType, change: (String) -> Unit,
) = Box(
  Modifier.fillMaxWidth().ink(Edge.BOX, seed).heightIn(min = 46.dp).padding(horizontal = 14.dp, vertical = 8.dp),
  Alignment.CenterStart,
) {
  Field(
    value, change, hint, label, Modifier.fillMaxWidth(), 16,
    keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = type),
    secret = if (type == KeyboardType.Password) PasswordVisualTransformation() else VisualTransformation.None)
}

// MARK: 小窗

@Composable private fun Dialog(m: Diary, panel: Panel) = Box(
  Modifier.padding(horizontal = 26.dp, vertical = 20.dp).fillMaxWidth()
    .then(if (panel == Panel.Arrived) Modifier else Modifier.ink(Edge.BOX, 4))) {
  Column(
    Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 32.dp), Arrangement.spacedBy(16.dp),
    Alignment.CenterHorizontally,
  ) {
    @Composable fun title(s: String) = Script(s, 25, align = TextAlign.Center)
    @Composable fun note(s: String) = Script(s, 15, align = TextAlign.Center)
    when (panel) {
      Panel.Unpair -> {
        val d = m.medal.devices.firstOrNull { it.mac == m.medal.current }
        title("取消配对？")
        note(if (d != null && m.medal.devices.size > 1) m.medal.label(d) else "以后收奖章不用连接")
        LabelButton("取消配对", primary = true) { m.unpair() }
        LabelButton("返回") { m.dismiss() }
      }
      Panel.Reset -> {
        title("从头开始？")
        note("小猫、奖章和说过的话都会清空")
        LabelButton("清空", primary = true) { m.clear() }
        LabelButton("取消") { m.dismiss() }
      }
      Panel.Rename -> {
        title("它叫什么")
        NameField(m)
        LabelButton("就叫这个", primary = true) { m.nameCat() }
      }
      Panel.Offline -> {
        title("还没连上")
        LabelButton("再试一次", primary = true, enabled = !m.retrying) { m.retry() }
        LabelButton("填 API Key") { m.swap(Panel.ModelKeys) }
      }
      Panel.Arrived -> {
        PlaneStatus(m, true)
        LabelButton("稍后") { m.dismiss() }
      }
      else -> {}
    }
  }
  if (panel == Panel.Rename || panel == Panel.Offline) CloseButton(m, Modifier.align(Alignment.TopEnd))
}

@Composable private fun PlaneStatus(m: Diary, popup: Boolean, modifier: Modifier = Modifier) =
  Column(modifier, Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    Plane(if (popup) 150 else 202, Modifier.padding(bottom = 14.dp))
    val p = m.book.planes.firstOrNull()
    if (p == null) Script("还没有纸飞机", 28) else {
      Script(
        if (p.award == null) "纸飞机\n还在路上" else "纸飞机\n飞回来了", if (popup) 25 else 28, align = TextAlign.Center)
      if (p.award != null) LabelButton("收下", primary = true) { m.approach(p.id) }
      else Script("有人颁奖，它就飞回来", 15, align = TextAlign.Center)
      val waiting = m.book.planes.count { it.award == null }
      if (!popup && waiting > (if (p.award == null) 1 else 0)) Script("$waiting 架在路上", 15)
    }
  }

/** 配了不止一块就先选一块，只有一块就不问。连上了自动打开 */
@OptIn(ExperimentalLayoutApi::class)
@Composable private fun Approach(m: Diary, id: Int) {
  var ready by remember { mutableStateOf(false) }
  var picked by remember { mutableStateOf(false) }
  val medal = m.medal
  val choosing = medal.devices.size > 1 && !picked
  LaunchedEffect(Unit) {
    delay(1500)
    ready = true
  }
  val go = ready && !choosing && m.active && medal.state == State.ON
  LaunchedEffect(go) { if (go && m.panel == Panel.Near(id)) m.collect(id) }
  Column(Modifier.safe(), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(Modifier.weight(1f)) {
      Fit {
        Column(verticalArrangement = Arrangement.spacedBy(40.dp), horizontalAlignment = Alignment.CenterHorizontally) {
          Script(if (choosing) "放进哪一块" else "正在靠近奖牌", 28)
          if (choosing) {
            FlowRow(
              Modifier.padding(horizontal = 34.dp),
              Arrangement.spacedBy(14.dp, Alignment.CenterHorizontally), Arrangement.spacedBy(24.dp), maxItemsInEachRow = 2) {
              for (d in medal.devices) {
                Column(
                  Modifier.press {
                    medal.choose(d.mac)
                    picked = true
                  }, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally,
                ) {
                  Device(d.kind, emptyList(), 140)
                  Script(medal.label(d))
                }
              }
            }
          } else Device(medal.kind, emptyList(), 206, medal.state != State.ON)
        }
      }
      Back(m)
    }
    LabelButton("直接打开", Modifier.padding(bottom = 24.dp), primary = true) { m.collect(id) }
  }
}
