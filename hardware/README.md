# 奖牌

| 目录 | 内容 |
| --- | --- |
| `firmware/` | 固件源码，`pio run` 一次编两款。GPL-3.0 |
| `flash/` | 编译好的固件、Mac 一键烧录，先看 `刷机说明.md` |
| `case/` | 小方块版外壳，先看 `说明.md` |
| `stand/` | 全息版支架和小猫底座，先看 `打印说明.md` |
| `PROTOCOL.md` | 蓝牙传图协议 |

适用的板子：ESP32-S3R8、8 MB 闪存、8 MB PSRAM、ST7789 240×240 屏，引脚在 `firmware/platformio.ini`。App 怎么和它配对见 [`docs/HARDWARE.md`](../docs/HARDWARE.md)。
