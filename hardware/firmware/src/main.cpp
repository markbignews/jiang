// 讲奖奖牌固件。
// 改自 HoloCubic_AIO（ClimbSnail，GPL-3.0）：https://github.com/ClimbSnail/HoloCubic_AIO
// 2026-12 的改动：去掉原来的天气、相册等应用和 LVGL，只留蓝牙收图；
// 加上配对画面、开奖彩纸、摇一摇翻面，分成全息版和小方块版。
// 本目录同样以 GPL-3.0 发布，见 LICENSE。
#include "app/ble_image/ble_image_s3.h"

void setup() { ble_image_s3_begin(); }
void loop() { ble_image_s3_loop(); }
