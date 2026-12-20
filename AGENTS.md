# 讲奖 JIANG：给编码代理的说明

产品名是「讲奖」，英文和代码里仍写 JIANG，核心交互叫 Touch n Talk（按住说话）。旧截图里的「奖奖」是旧名，不用跟。

实体奖牌有两款，平级、功能一样：**全息版**隔着棱镜看，奖章浮在空中；**小方块版**直接看屏幕。不分主次，不写「Plan A / Plan B」，也不做成角色。

手绘风语音日记。用户按住话筒说一句，匿名寄给陌生人；有人颁奖了，奖章才飞回来，小猫戴上。用户也给陌生人颁奖。没有好友，没有名字。

现状：网页版（也是 Windows 和 Mac 版）和 Rust 后端已完成，安卓版在 `android/`，写完还没编译。**你的任务：在 `ios/` 里做原生 SwiftUI 版，行为和画面与网页版一致，并接上实体奖牌。最低 iOS 18。**

## 先读

先看 `docs/STATUS.md`：目前的状态、已知问题和要做的事。然后：

1. `docs/IOS_SPEC.md`：每个页面、状态、文案、尺寸
2. `docs/DRAWING.md`：画笔、小猫、奖章、动作、飞行，以及数据文件格式
3. `docs/API.md`：后端接口和录音格式
4. `docs/HARDWARE.md`：实体奖牌、配对和传图协议
5. `docs/PLAN.md`：分几步做、每步怎么算完成、默认决定

说法有冲突时按这个顺序信：用户当面说的 > `web/index.html` 的实际行为 > `docs/ref/screens/` 截图 > 这些文档。`docs/PRD.md` 是最新的，用来了解产品目标和范围，实现细节仍以这里为准。

## 命令

```bash
cd server && cargo test && cargo run      # 后端和网页：http://localhost:8000
node docs/ref/pen-reference.mjs           # 画笔参考实现自检
node docs/ref/badge-flight-reference.mjs  # 奖章、选外观、飞行的参考实现自检
```

在仓库根目录运行以下命令。模拟器、服务端和字体设置见 `ios/README.md`。

```bash
swift test --package-path ios/JiangCore
xcodebuild -project ios/Jiang.xcodeproj -scheme Jiang -destination 'platform=iOS Simulator,name=iPhone Air' build
xcodebuild -project ios/Jiang.xcodeproj -scheme Jiang -destination 'platform=iOS Simulator,name=iPhone Air' test
```

## 不能改的

- **全部手绘。** 控件、边框、图标都用 `pen` 画。不用 SF Symbols、系统 TabView、系统导航栏、系统弹窗外观，也不用 Liquid Glass。例外只有系统权限框、键盘、分享面板。
- **所有文字都用手写体** `docs/ref/fonts/JiangHand-Regular.ttf`。出现苹方就是没做对。
- **不重画美术。** 小猫、奖章、图案都从 `docs/ref/data/*.json` 读，不要自己另画一套，也不要换成位图。
- **模型只出文字和图案编号**，外观由 App 拼。每枚奖章得到时就把外观存下来，以后不再重算。
- **语音识别有开关。** 默认「手机识别」，声音不出手机，失败了也不许自动改走联网；「联网识别」才会把声音发出去。
- **模型可以由用户自己填。** 设置 → 模型，语音输入和分析各一组（地址、Key、模型名，OpenAI 格式）。填了的那一项手机直接调用，没填的走后端。Key 只存钥匙串，不写进代码、日志、日记文件或 Git。App 里不内置任何 Key。
- **文案少。** 只用 `IOS_SPEC.md` 里的字，不加说明、引导、副标题。
- **奖章只来自真人。** 不加倒计时，不自动发奖，也不让 AI 代替颁奖的人。
- 标题不出现性别称呼，原话原样显示；类别只在后台用，界面上不显示。
- 用户原话不写日志，不进崩溃信息，不加统计 SDK。
- 不加没要求的功能。不用第三方库；确实需要时先问。

## 做事方式

- 先写能用数据核对的部分（画笔、外观计算），测试过了再做界面。
- 每完成一个页面，在模拟器截图，和 `docs/ref/screens/` 同名图对照，浅色深色都看。
- 没跑过的就说没跑过。需要真机、Key、签名账号才能验证的，列出来交给用户。
- 不改 `web/`、`server/`、`docs/ref/`，除非发现真正的错误。改之前先说明原因。
