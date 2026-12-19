# 讲奖 · iPhone

在 Xcode 打开 `Jiang.xcodeproj`，选择共享方案 Jiang 和 iPhone Air 模拟器，按 ⌘R。最低系统 iOS 18，仅支持 iPhone 竖屏。界面用 SwiftUI 和 Canvas 绘制，JiangCore 依赖 Foundation 和 CoreGraphics。原始画稿与校验数据在仓库的 `docs/ref/data/`。

## 怎么用

1. 选一只猫，给它起名，留空就用这只猫自带的名字。
2. 在设置 → 模型里填分析用的 API Key，或者按下面连接自己的服务。两样都没有时，按录音会弹「还没连上」。
3. 按住说话，松开后成句。点「改」可编辑原话。纸条停留 4 秒后折成飞机。
4. 正式寄送需要后端和另一位用户颁奖，没收到时一直显示「还在路上」。没有自动回奖。

演示：设置 → 演示 → 开。陌生人的话和飞回来的颁奖用准备好的内容，录音和标题照常是真的。「还原额度」让今天又能说 5 句。

`Samples.swift` 和 `-uiTest` 启动参数只给自动化测试用，正式版不包含。

## 连接自己的服务

在仓库根目录按 `docs/API.md` 配置服务端环境，进入 `server/` 运行 `cargo run`。Debug 模拟器默认访问 `http://localhost:8000`，健康检查需要 `ready` 和 `voice` 同时为真。首次授权麦克风后再按住录音，最长 60 秒。

真机的 localhost 指向手机自身。复制下面这行到本目录的 `Local.xcconfig`，换成手机可达的服务地址。文件已被 Git 忽略。`$()` 用于避免 xcconfig 将双斜线解析成注释。

```xcconfig
JIANG_SERVER = https:/$()/your-host.example
```

Release 默认没有后端地址，构建会检查是否设置 HTTPS。模型凭证只放在服务端。真机需要在 Xcode 里选择开发团队并替换占位标识符 `com.example.jiang`。

## 实体奖牌

实体奖牌有两款，平级、功能一样：**全息版**隔着棱镜看，奖章浮在空中；**小方块版**直接看屏幕。设置页把两款并排画出来，系统选择框里也各有名字和图。

真机打开「设置」→「硬件」→「添加硬件」。系统保存配对，旧版自行扫描得到的 UUID 不再使用，原先绑定过的设备需要重新添加。前台连接时优先同步已佩戴的奖章，最多 10 枚。已连接可更改亮度、熄屏时间和画面方向。设备不在身边时可直接打开纸飞机。

设备需要对应的全息版或小方块版固件。取消配对时只有在线且支持 CLEAR 的设备才能清除已存图片。详见[真机验收清单](../docs/HARDWARE.md)。

## 字体和画稿

工程内置完整的 JiangHand-Regular，原件与两份 OFL 许可保存在 `docs/ref/fonts/`。构建时 Xcode 将 `Jiang/` 里的字体和许可一起打包。Debug 和 Release 的 UIAppFonts 均注册同一文件。所有界面文字通过 HandFont 使用该字体。无需另行下载字体。

App 图标由交接数据中的三花猫和奖章渲染导出。App 内的猫与奖章按路径绘制，已获得的奖章保留生成时的外观参数。

## 测试

以下命令在本目录执行。UI 测试需要安装对应的模拟器运行时，也可直接按 ⌘U。Xcode 的测试报告里保留了浅色、深色和其他布局的截图。

[画面对照](Verification/Compare.html) 可直接用浏览器离线打开。浅色与深色共 34 组，三段动画各 12 组。左侧是网页实录，右侧是 iPhone Air 模拟器画面。[验收记录](Verification/Review.md) 说明各处差异。

- `testBundledHandwriting` 通过 UIFont 和 Core Text 检查手写体名称以及界面字形。
- `testMotionFrames` 在 Debug 下固定飞行时钟，截取每个参考时间点。小猫循环动作和系统状态栏仍按模拟器时钟绘制。两端画面高度与安全区有差异，截图用于目视检查。
- `testFlights` 在 390 点画布检查飞机与奖章每一帧、挂绳状态、落点和缩放。实际页面使用 SwiftUI 锚点读取纸条和小猫位置。
- 重新生成对照页时，先用 `xcrun xcresulttool export attachments --path 测试结果.xcresult --output-path 附件目录` 导出全部 UI 测试附件，再运行 `python3 Verification/compare.py 附件目录`。脚本使用 macOS 的 sips，自动按名称匹配截图。

## 数据和发布前检查

- 存档位于 Application Support 的 `journal.json`，含猫、原话、摘要、颁奖词、奖章、待寄送和回执队列。录音不写入日记。外观保存在 UserDefaults。旧版迁移保留猫名和非预置奖章，移除旧版模拟航班及三枚预置奖章。
- 匿名身份和待注销的凭据保存在钥匙串。清空后会尝试注销，离线时下次联网重试。前台约每 5 秒同步一次，失败后约 15 秒重试。寄送时使用同一张纸条的唯一键去重。
- 真实模式会把录音与文本发送给配置的服务。其他用户可以读到寄出的原话。发布前需核对数据保留策略、第三方 AI 告知与同意、隐私声明。
- 真机还需验证双端寄送、语音识别、权限、音频中断、切换设备、断网重试、VoiceOver、减弱动态效果、长列表、分享和实体蓝牙奖牌。AccessorySetupKit 配对和奖章传输仍需真机与实体奖牌验证。
