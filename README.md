# 讲奖 JIANG

**今天的小事，也值得一枚奖章。**

![讲奖和两款实体奖牌](assets/hero.png)

你有没有过这种一天：在图书馆坐了八个小时，效率稀烂，但没跑。没人知道，第二天自己也忘了。

我们觉得这种事该发个奖。

所以做了讲奖：按住话筒，说一句今天的事。它会折成纸飞机，匿名飞给一个陌生人。那个人看见了，给你颁一枚奖章，你的小猫就戴上它。

讲了，就有奖。名字就是这么来的。

## 怎么玩

![主要页面](assets/screens.png)

1. **选只猫。** 九只，都有自带的名字。不想起名就用现成的，叫花卷也挺好。
2. **按住，说话。** 说完松手，AI 把它写成一句标题。写歪了，4 秒内可以改。
3. **飞走。** 纸条折成飞机，匿名寄出。对方只看到一只猫和你说的话。
4. **等一个人。** 没有倒计时，也没有机器人假装路人。有人颁了，它才飞回来。
5. **去给别人颁一个。** 每颁一个，今天就能多说一句。这条规则 App 里没写，你看到这儿算赚了。

没有排名，没有连续打卡，没有「你已落后 87% 的用户」。

## 猫和奖章

![九只猫和八种动作](assets/cat.png)

说学习，它捧书；说熬夜，它在月亮底下打瞌睡。它全程不说话，但你会觉得它听懂了。

![24 枚预设奖章](assets/medal.png)

全部是手绘风：线条会抖，会断，没有一根是直的。其实是代码画的，一支「笔」画完整个 App，包括按钮。奖章也不是 AI 生成的图，AI 只负责起名和挑图案，剩下的由 App 当场拼出来。

想看这支笔怎么写的，去 [`docs/DRAWING.md`](docs/DRAWING.md)。颜色、字号、动画时长都在 [`docs/PRD.md`](docs/PRD.md) 的「设计语言」。

## 奖章可以拿在手里

![两款奖牌](assets/medals.png)

手机里的奖章滑一下就过去了，所以我们又做了个能放桌上的。两款，功能一样，看你喜欢哪种：

- **全息版**：隔着一块方镜看，奖章浮在空中。
- **小方块版**：直接看屏幕，背后有个夹子，致敬 iPod nano。

收到新奖章，它会自己放一次彩纸。摇一摇，奖章像硬币一样翻到下一枚。就这些，没有别的按钮。

![开奖和翻面](assets/medal-motion.gif)

## 跑起来

**iPhone App**（Xcode，iOS 18 起）

打开 `ios/Jiang.xcodeproj`，选 Jiang，按 ⌘R。然后在设置 → 模型里填「分析」用的 API Key，OpenAI 格式的都行。语音识别默认用手机自带的，声音不出手机，也不用 Key。

只有一个人也能玩完整流程：设置 → 演示 → 开，里面住着 20 位准备好的陌生人。

**后端**（Rust，真的要寄给陌生人时才需要）

```bash
cd server
cp .env.example .env   # 填 LLM_KEY
cargo run --release    # http://localhost:8000
```

**电脑版**（Windows 和 Mac，其实就是网页）

后端跑起来以后，用 Chrome 或 Edge 打开 <http://localhost:8000>，点地址栏右边的安装图标，它就有自己的图标和窗口了。功能和 iPhone 版一样，奖牌也能用蓝牙连。语音和分析都走后端，Key 只填在 `server/.env`，网页里碰不到。Safari 和 Firefox 能说话，但连不了奖牌。

放到网上给别人用，要有 https，不然浏览器不给麦克风。

**安卓版**（Kotlin + Jetpack Compose，Android 12 起）

用 Android Studio 打开 `android/`，怎么编译写在 [`android/README.md`](android/README.md)。代码写完了，还没编译过。

**奖牌**（ESP32-S3R8，8 MB 闪存，240×240 的 ST7789 屏）

Mac 上插好 USB，双击 `hardware/flash/` 里的 `烧全息版.command` 或 `烧小方块版.command`。想自己编译：

```bash
cd hardware/firmware
pio run
```

## 现在到哪了

实话实说：

- App 的主流程在模拟器上跑通过。**最近加的一批功能（选猫、手机识别、演示、配多块奖牌等）代码写完了，还没编译测试。** 你拉下来编不过，是我们的问题，不是你的。
- 电脑版（网页）在 Chromium 里跑通了全流程，用的是模拟的模型接口和模拟的奖牌，还没接过真奖牌。
- 安卓版只写了代码，还没编译过。
- 后端用模拟接口测过，还没接过真 Key。
- 两款固件都能编译，最新的画面还没在真设备上看过。外壳还没真的打印过。
- **还没有内容过滤、举报和屏蔽。** 陌生人能看到彼此说的话，所以别直接拿去上线。

完整清单在 [`docs/STATUS.md`](docs/STATUS.md)。

## 你说的话去了哪

- 录音不保存。默认用手机识别，声音不离开手机。你自己换成「联网识别」时，声音会发给你填的那家 AI，没填就发给后端。
- 说的文字会发给你填的那家 AI 来写标题，没填就由后端转给它配的那家。
- 寄出去的标题和原话存在后端，陌生人能看到原话。「从头开始」会一起删掉。
- 没有账号、手机号和统计 SDK。API Key 只存在手机的钥匙串里。

## 东西都放在哪

| 目录 | 里面是什么 |
| --- | --- |
| `ios/` | iPhone App，SwiftUI |
| `web/` | 网页版，也是 Windows 和 Mac 版。图案库 `icons.json` 前后端共用 |
| `android/` | 安卓 App，Kotlin + Jetpack Compose |
| `server/` | 后端，Rust + SQLite |
| `hardware/firmware/` | 奖牌固件源码 |
| `hardware/flash/` | 编译好的固件和一键烧录 |
| `hardware/case/` `hardware/stand/` | 外壳和支架，可以打印 |
| `docs/` | PRD、界面规格、画法、接口、硬件说明 |

## 想一起搞

欢迎。最缺的是这几样：

- 有 iPhone 和板子的人，帮忙真机跑一遍
- 内容过滤和举报
- 更多图案。现在有 89 个，还没有「修好了打印机」

直接开 issue 或 PR。开之前看一眼 [`AGENTS.md`](AGENTS.md)，里面有几条不能动的，比如不加倒计时，不让 AI 冒充颁奖的人。

要是你今天也干了件没人看见的事，开个 issue 说说也行。

## 许可证

App、后端、美术和外壳是 [MIT](LICENSE)，随便用。奖牌固件是 [GPL-3.0](hardware/firmware/LICENSE)，因为它改自 [HoloCubic_AIO](https://github.com/ClimbSnail/HoloCubic_AIO)。字体是 SIL OFL。细节和致谢在 [`THIRD_PARTY.md`](THIRD_PARTY.md)。

---

**In English:** JIANG is a hand-drawn voice journal for iPhone. Hold the mic, say one small thing about your day, and it flies off to a stranger as a paper plane. If they like it, they send back a medal, and your cat wears it. No streaks, no rankings, no bots pretending to be people. There is an optional ESP32-S3 desk medal too.
