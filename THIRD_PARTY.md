# 许可证和致谢

| 部分 | 许可证 |
| --- | --- |
| `ios/` `android/` `server/` `web/` `docs/` `assets/`，以及 `hardware/case` `hardware/stand` 的外壳和支架 | MIT，见 [LICENSE](LICENSE) |
| `hardware/firmware/` 的源码和 `hardware/flash/` 里编译好的固件 | **GPL-3.0**，见 [hardware/firmware/LICENSE](hardware/firmware/LICENSE) |
| 手写字体 `JiangHand-Regular.ttf` | SIL OFL 1.1，许可证和字体放在一起 |

固件改自 [HoloCubic_AIO](https://github.com/ClimbSnail/HoloCubic_AIO)（ClimbSnail，GPL-3.0），改了什么写在 `hardware/firmware/src/main.cpp` 开头。所以你改了固件再发布，也要用 GPL-3.0 开源。

## 站在谁的肩膀上

- [HoloCubic](https://github.com/peng-zhihui/HoloCubic)，稚晖君：透明小方块的起点
- [HoloCubic_AIO](https://github.com/ClimbSnail/HoloCubic_AIO)，ClimbSnail：固件的底子
- 小赖字体和 Mali：合成了 App 里的手写体
- 固件用到的库：[TFT_eSPI](https://github.com/Bodmer/TFT_eSPI)、[TJpg_Decoder](https://github.com/Bodmer/TJpg_Decoder)、[NimBLE-Arduino](https://github.com/h2zero/NimBLE-Arduino)、[Adafruit NeoPixel](https://github.com/adafruit/Adafruit_NeoPixel)、Arduino-ESP32。编译时自动下载，各自的许可证不变
- 后端用到的 Rust 库见 `server/Cargo.toml`

奖章的结构参考了 Apple Fitness，小方块版的外形致敬 iPod nano。本项目和 Apple 没有关系。
