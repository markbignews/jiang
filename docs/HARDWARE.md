# 硬件

设备协议在 `hardware/PROTOCOL.md`。这份讲 App 怎么配对和传奖章，以及固件改了什么。固件源码在 `hardware/firmware/`，两个目标：`JIANG_HOLO` 和 `JIANG_NANO`。全部没有用真设备测过。

## 两款设备

两款奖牌是平级的，功能完全一样，只是看的方式不同，喜欢哪款用哪款。App、选择框和文档里都叫这两个名字，不分主次，不用「Plan A / Plan B」「备用」。画成手绘的实物样子，不加脸和手脚。

| | 全息版 | 小方块版 |
| --- | --- | --- |
| 广播 ID（选择框靠它区分） | `7A100011-6B36-4D47-A531-6CF3E591A100` | `7A100012-6B36-4D47-A531-6CF3E591A100` |
| 蓝牙名 | `JIANG-H` | `JIANG-N` |
| `INFO` 里的 `model` | `holo` | `nano` |
| 怎么看 | 隔着方镜看，奖章像悬在中间。方镜插在两只角的支架上，形状照 `hardware/stand/model2.step` | 直接看屏幕。方形小屏、背后一个夹子，致敬 iPod nano 第六代（界面和选择框里不写这个名字） |
| 画面 | 纯黑底，固件自动左右镜像 | `#faf6ec` 底，不镜像 |
| 出厂亮度 | 100 | 70 |
| App 里的图 | `cube.json` | `slab.json` |

其余完全一样，同一份源码。App 连上后看 `model` 决定底色和图，并记住。`model` 缺失就是旧固件，当全息版用。

## App：配对

用苹果的 AccessorySetupKit，**最低 iOS 18**。点「添加硬件」弹出系统选择框，按广播 ID 分别显示「全息版」或「小方块版」和各自的图，点一下就配好；不弹蓝牙权限，也不用去系统设置。

- 代码都写好了，见下面「编译、接上、测试」。
- 授权由系统保存，用 `session.accessories` 读，App 不用自己存 UUID。用户在系统设置里移除，App 会收到 `accessoryRemoved`。
- 配好以后一直连着。断开 1 秒后再调 `connect`，它不会超时，设备回到身边就自动连上。系统还在断开旧连接（`disconnecting`）时等 0.5 秒再试，不能什么都不做。连上 8 秒没握完手、或命令超时，就断开重来。退到后台不主动断开，回到前台发一次 `INFO` 确认还活着。不开后台蓝牙。
- 拿到授权以后才创建 `CBCentralManager`。
- 选择框里的图：手绘设备垫一张米色圆角纸，3 倍分辨率，浅色和深色背景都要看得清。
- 先不写 `NSBluetoothAlwaysUsageDescription`。苹果文档只说不会弹权限框，没说这个键可以省。真机上如果因为缺它而崩溃，就加回去，写「用来连接你的实体奖牌」。
- 模拟器不能用，必须真机。

设置页「硬件」一栏的四种样子见 `IOS_SPEC.md` 5.9。

## 编译、接上、测试

代码在 `ref/hardware/`，**都没有编译过**。编译错误直接修；顺序、数值、协议不要改，觉得有错先说明原因。

| 文件 | 放哪里 | 做什么 |
| --- | --- | --- |
| `BadgeCase.swift` | JiangCore | 选奖章、打包、CRC、分包、方块的动作 |
| `BadgeCaseTests.swift` `sample.hca` | JiangCore 的测试 | 不用真机，标准答案来自网页 |
| `MedalLink.swift` | App | 配对、重连、自动传 |
| `BadgeFrame.swift` | App | 奖章画成 240×240 JPEG |
| `TransparentCube.swift` `../data/cube.json` `slab.json` | App | 设置里的两种设备 |
| `Info.plist.xml` | App 的 Info.plist | 不加会崩溃 |

接线只有五处，`BadgeArt` `theme` `store` 换成你已有的名字：

```swift
// 1. 启动时
medal.shelf = {
    let list = BadgeCase.shelf(store.badges, worn: { $0.worn })
    guard !list.isEmpty else { return nil }
    let key = list.map { [$0.spec.shape, $0.spec.fill, $0.spec.band, $0.spec.deco, $0.spec.icon].joined(separator: "|") }.joined(separator: "\n")
    return (key, { kind in try list.map { try BadgeFrame.jpeg(BadgeArt(spec: $0.spec, halo: .fixedLight), on: kind) } })
}
medal.start()
// 2. 收下奖章、戴上、摘下之后
medal.badgesChanged()
// 3. 设置里；一枚都没有时传一枚「小事做成奖」的外观
TransparentCube(kind: medal.kind, count: specs.count, dimmed: medal.state == .away || medal.state == .linking, color: theme.color) { BadgeArt(spec: specs[$0]) }
// 4. 「正在靠近奖牌」：count 传 0；medal.state 变成 .on，并且至少停了 1.5 秒，就打开
// 5. 设置项。当前值读 medal.info，失败提示「没改成，靠近一点再试」
try await medal.brightness(70)      // 暗 30、正常 70、亮 100
try await medal.sleep(after: 60)    // 1 分钟 60、5 分钟 300、常亮 0
try await medal.turn()              // 转一下
```

按这个顺序测：

1. `BadgeCaseTests` 全过。
2. 把 `BadgeFrame.jpeg` 的结果存成图看：全息版黑底、小方块版米白底，都有白边、没有裁切，正好 240×240，每枚 10～25 KB。
3. 真机加真设备：配对时不弹蓝牙权限；状态从「正在放奖章」变成「已放 N 枚」；记下 10 枚用了几秒。
4. 退出再打开 App，自动连上，并且**不重传**。收一枚新奖章，3 秒后自动更新。
5. 传到一半关掉设备：App 不卡，设备重启后还是旧的奖章，连上后重新传。
6. 设备刷好 `hardware/flash/` 里对应的固件，来回摇两下换一枚；传完第一枚是戴着的那枚。
7. 取消配对，设备回到「打开讲奖 添加硬件」；再配一次，能重新传。
8. 亮度、自动熄屏、画面方向改了马上生效；断电重开后还在。
9. 两种设备各配一次，选择框里的图要对。
10. 断连各试 5 次，都要自己连回来：拿远再拿近、设备断电再上电、手机蓝牙关了再开、切到后台马上切回、退到后台 1 分钟、划掉 App 重开、传到一半断开。记下每次几秒。没连回来的，在 Xcode 控制台按 `medal` 过滤，附上日志。
11. 开奖动画：收一枚新奖章，设备放 5 秒彩纸，停在新的那枚；点「戴上」后重传，不再放第二次；断开重连也不放。和手机上奖章升起差多少秒，记下来。
12. 摇一下，奖章翻到下一枚，不闪、不花屏。

第 3 到 12 条没有设备就写明没测，不要写成通过。

## 放奖章

设备最多放 10 枚。硬件上只有一个交互：**摇一下，换下一枚**。

- 顺序：戴着的排最前，其余按最新，取前 10 枚。
- 每枚画成 240×240 Baseline JPEG，底色按设备（全息版纯黑，小方块版 `#faf6ec`），奖章 192×199 居中，质量 85%，约 12 KB。不放字、不放猫。
- 打包成一个 HCA1，**每一帧的 `delay_ms` 都写 65535**。固件看到这个就当成奖章集，不自动轮播。只有一枚时也这样打包。
- 什么时候传：连上时；奖章有变化后 3 秒。和上次一样（内容相同，并且 `INFO.bytes` 等于上次的大小）就不传。
- 在后台传，不弹窗。传坏了发 `ABORT`，设备留着旧的，下次连上再传。一枚都没有时不传。
- 流程：`START_ANIM <字节> <crc32>` → `READY <每包上限>` → 每 8192 字节等一次 `PROG` → `END`，最多等 45 秒。窗口最后一包要截断，不能跨过 8192 的边界。iOS 用 `.withoutResponse`，并看 `canSendWriteWithoutResponse`。
- 网页里对应的是 `shelf` `frame` `packed` `stock`。

## 透明方块

App 里用一个透明四方块代表设备，奖章悬在中间，像投影。没配对时也显示，用自己的奖章；一枚都没有就用「小事做成奖」的样子。

- 图形在 `ref/data/cube.json`，视图是 `TransparentCube.swift`。画布 206×204，奖章在 (55,43)，大小 92×96。奖章上下浮动 6，一个来回 6.8 秒。
- 多于一枚时，每 4 秒方块自己左右摇 0.6 秒，摇到 0.48 秒换下一枚。这是演示，不接收用户操作，也不和真设备同步。
- 不在身边时奖章变淡到 30%。「正在靠近奖牌」用同一个方块，里面是空的。
- 减弱动态效果时不摇不浮，直接换。

## 设备：改了什么

配对：两款各有自己的广播 ID，和蓝牙名在同一个广播包里；两款通用的服务 UUID `7A100001…` 在扫描回应里，连上后用它通信。旧固件没有广播 ID，选择框里不会出现，要先烧新固件。断开会重新广播，不要求系统配对。

固件改动只在 `src/app/ble_image/`：

- `shake.h`（新）：来回摇两下算一次，加速度超过 0.9 g，方向反复 4 次，每次间隔 40～400 毫秒；识别后歇 0.8 秒。
- `ble_image_s3.cpp`：奖章集不轮播，摇一下换下一枚；刚唤醒的 0.8 秒内不算，免得拿起来就换；传感器从 50 毫秒读一次改成 20 毫秒。

- 镜像由版本决定，`CFG ROT` 只剩四个方向，回复的是实际值（全息版 4～7，小方块版 0～3）。
- 没配对时显示「打开讲奖 添加硬件」（`pair_page.h`）。蓝牙收到第一条 `INFO` 就算配对好了，没有奖章时只画一圈点。`CLEAR` 会清掉奖章并回到配对画面，App 取消配对时要发。旧固件留下的图不再显示。
- 灯默认不亮，传输时也不再亮蓝灯。
- `INFO` 多了 `model` 和 `fw`（有动画的是 3）。
- 开奖动画在 `party.h`，彩纸路线和 `Confetti.swift` 逐片相同。固件把新传来的每一帧和存着的比，有没见过的就放，停在那一枚，App 不用发命令。`PARTY` 可以重放一次试效果。
- 摇一摇换奖章是 0.65 秒的翻转，在 `flip.h`。
- 全息版显示前把奖章外面的底抠成纯黑（`backdrop.h`），米白底的旧图和压缩杂点都会去掉。小方块版不抠。
- 广播间隔 20 毫秒；传图时连接间隔 15 毫秒，平时放慢到 90～105 毫秒，超时 6 秒。都按苹果配件指南。

没有动的：60 秒不动就熄屏、动一下就亮，命令，协议。没读到传感器时，奖章集会退回自动轮播，65 秒一枚。原版见 [HoloCubic_AIO](https://github.com/ClimbSnail/HoloCubic_AIO)。编译好的在 `hardware/flash/`，附刷机说明。

要在真机上试的：力度 0.9 g 合不合手；10 枚要传多久；放慢连接后改设置的反应够不够快。方向不正就用「转一下」，设备会记住。
