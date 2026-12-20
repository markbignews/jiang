#if defined(HOLOCUBIC_S3R8_BLE_STUDIO)
#include "ble_image_s3.h"
#include "shake.h"
#include "pair_page.h"
#include "party.h"
#include "flip.h"
#include "backdrop.h"
#include <Arduino.h>
#include <Adafruit_NeoPixel.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <SPIFFS.h>
#include <TFT_eSPI.h>
#include <TJpg_Decoder.h>
#include <Wire.h>
#include <esp_heap_caps.h>
#include <ctype.h>
#include <math.h>
#include <freertos/queue.h>

namespace {
// 两个版本同一份源码，只差这几项（platformio.ini 里选）。
// 全息版隔着棱镜看：画面左右镜像，黑底等于透明。小方块版直接看屏幕：不镜像，米白底。
#if defined(JIANG_NANO)
constexpr char MODEL[] = "nano", DEVICE_NAME[] = "JIANG-N";
constexpr char PRODUCT[] = "7a100012-6b36-4d47-a531-6cf3e591a100";
constexpr uint8_t MIRROR = 0, DEFAULT_BL = 70;
constexpr uint16_t PAPER = 0xFFBD; // #faf6ec
constexpr uint16_t RING = 0xC5B2;
#else
constexpr char MODEL[] = "holo", DEVICE_NAME[] = "JIANG-H";
constexpr char PRODUCT[] = "7a100011-6b36-4d47-a531-6cf3e591a100";
constexpr uint8_t MIRROR = 4, DEFAULT_BL = 100;
constexpr uint16_t PAPER = TFT_BLACK;
constexpr uint16_t RING = 0x8C2D;
#endif
// 名字不超过 8 个字符，才能和 128 位 Service UUID 放进同一个 31 字节广播包。
static_assert(sizeof(DEVICE_NAME) - 1 <= 8, "name too long");
constexpr uint32_t MAX_IMAGE = 131072, MAX_ANIM = 1048576;
constexpr char IMAGE[] = "/ble_img.jpg", ANIM[] = "/ble_anim.hca";
constexpr char TEMP[] = "/ble_upload.tmp", PREVIOUS[] = "/ble_previous";
constexpr char SERVICE[] = "7a100001-6b36-4d47-a531-6cf3e591a100";
constexpr char CONTROL[] = "7a100002-6b36-4d47-a531-6cf3e591a100";
constexpr char DATA[] = "7a100003-6b36-4d47-a531-6cf3e591a100";
TFT_eSPI display;
Adafruit_NeoPixel pixels(2, 39, NEO_GRB + NEO_KHZ800);
Preferences prefs;
NimBLECharacteristic *control;
NimBLEServer *server;
portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;
enum Channel { USB, BLE };
struct Command { char text[80]; uint16_t session; };
QueueHandle_t commands;
uint8_t *incoming, *media;
uint32_t total, received, expectedCrc, mediaSize;
bool accepting, receiving, incomingAnim, mediaAnim, paused, fsReady;
volatile bool linked, disconnectPending;
volatile bool connLogPending, mtuLogPending;
volatile uint16_t connLogHandle, connLogItvl, discLogHandle, discLogItvl, mtuLogValue;
bool connParamsUpdated;
// 每次连接一个编号，旧连接排着队的命令不会混进新连接。greeted：这次连接说过话了。
volatile uint16_t session;
volatile uint32_t linkedMs;
volatile bool greeted;
uint32_t advertiseCheckMs;
const char *volatile callbackError;
uint16_t connHandle, bleChunk = 20, frameCount, frameIndex;
struct Frame { uint32_t offset, size; uint16_t delay; } frames[120];
Channel owner = USB;
uint8_t rotation = MIRROR, brightness = DEFAULT_BL;
uint16_t sleepTimeoutSec = 60;
bool sleeping, imuReady, imuHasBase;
// 奖章集：HCA1 每一帧的停留都写 65535，就不自动轮播，摇一下才换下一枚。
bool gallery;
// met：App 连过，不用再显示配对画面。own：存着的图是这版固件收到的；更早留下的旧图不再显示，文件留着。
bool met, own;
ShakeDetector shake;
// 动画。三张 240×240 的图放在 PSRAM：正在画的、现在这枚、刚才那枚。分配不到就没有动画，其他照常。
enum Motion : uint8_t { STILL, PARTY, FLIP } motion = STILL;
Party party;
Flip flip;
uint16_t *canvas, *artNow, *artBefore, *jpegTarget;
uint32_t motionFrom, motionFrames;
uint8_t imuAddr;
uint32_t lastActivityMs, lastImuPollMs;
float imuBaseA[3], imuBaseG[3];
// QMI8658 ±4g (8192 LSB/g) / 0x40 陀螺 (64 LSB/dps)；实机静止峰值 hpA=43.3 / hpG=115.4 LSB，阈值 >12x 峰值。
constexpr float IMU_ACC_THRESH = 1229.0f;  // ~0.15 g
constexpr float IMU_GYRO_THRESH = 1408.0f; // ~22 dps
uint32_t color = 0, nextFrame, lastRx, rendered, progressMark;
uint32_t userColor = 0; // 只显示奖章，灯默认不亮；CFG RGB 仍可用
char serialLine[80];
size_t lineUsed;
bool lineOverflow;
uint32_t binaryRemaining;

uint16_t u16(const uint8_t *p) { return p[0] | (uint16_t(p[1]) << 8); }
uint32_t u32(const uint8_t *p) { return u16(p) | (uint32_t(u16(p + 2)) << 16); }
uint32_t crc32(const uint8_t *p, uint32_t size) {
    uint32_t crc = 0xffffffff;
    for (uint32_t i = 0; i < size; ++i) {
        crc ^= p[i];
        for (uint8_t bit = 0; bit < 8; ++bit)
            crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
        if ((i & 4095) == 4095) yield();
    }
    return crc ^ 0xffffffff;
}
void reply(const String &text, Channel channel) {
    Serial.println(text);
    if (channel == BLE && linked && control) {
        // INFO 在小 MTU 下分片，换行是上位机的完整回复边界。
        String wire = text + "\n";
        uint16_t mtu = server->getPeerMTU(connHandle);
        size_t chunk = mtu > 3 ? mtu - 3 : 20;
        for (size_t pos = 0; pos < wire.length(); pos += chunk) {
            // 缓冲满了就等一下再发。少一片，App 收到的就是残缺的回复，会当成连接失败。
            for (int tries = 0; linked && tries < 200; ++tries) {
                os_mbuf *om = ble_hs_mbuf_from_flat(wire.c_str() + pos, min(chunk, wire.length() - pos));
                if (om) {
                    int rc = ble_gattc_notify_custom(connHandle, control->getHandle(), om);
                    if (rc != BLE_HS_ENOMEM && rc != BLE_HS_EBUSY) break;
                }
                delay(5);
            }
        }
    }
}
void setColor(uint32_t value) {
    color = value;
    pixels.fill(color);
    pixels.show();
}
void setBrightness(uint8_t value) {
    brightness = value;
    // 实机 GPIO46 背光为低电平有效（0 最亮、255 熄灭）。
    ledcWrite(0, 255 - (uint32_t(value) * 255 + 50) / 100);
}
void setRotation(uint8_t value) {
    // 镜像由版本决定，外面只能选四个方向。
    value = (value & 3) | MIRROR;
    rotation = value;
    // 横向镜像要换用对应的 80 像素 CGRAM 偏移，避免方向 5/7 裁切。
    uint8_t base = ((value & 4) && (value & 1)) ? ((value ^ 2) & 3) : (value & 3);
    display.setRotation(base);
    // 标准 ST7789 库只提供四个方向；高位在 MADCTL 中增加棱镜镜像。
    static const uint8_t mad[] = {0, TFT_MAD_MX | TFT_MAD_MV,
                                 TFT_MAD_MX | TFT_MAD_MY, TFT_MAD_MV | TFT_MAD_MY};
    uint8_t order = mad[value & 3];
    if (value & 4) order ^= (value & 1) ? TFT_MAD_MY : TFT_MAD_MX;
    display.writecommand(TFT_MADCTL);
    display.writedata(order | TFT_MAD_COLOR_ORDER);
}
bool jpegOutput(int16_t x, int16_t y, uint16_t w, uint16_t h, uint16_t *bitmap);
// 没配对：显示「打开讲奖 添加硬件」。配对了还没有奖章：只画一圈点。
void idlePage() {
    display.fillScreen(PAPER);
    if (!met) {
        display.startWrite();
        TJpgDec.drawJpg(0, 0, PAIR_PAGE, sizeof(PAIR_PAGE));
        display.endWrite();
        return;
    }
    for (int i = 0; i < 24; ++i) {
        float a = i * float(TWO_PI) / 24;
        display.fillCircle(120 + lroundf(sinf(a) * 78), 120 - lroundf(cosf(a) * 78), 2, RING);
    }
}
bool jpegOutput(int16_t x, int16_t y, uint16_t w, uint16_t h, uint16_t *bitmap) {
    if (y >= 240) return false;
    if (jpegTarget) { // 画进内存，给动画用
        for (int row = 0; row < h && y + row < 240; ++row)
            for (int col = 0; col < w && x + col < 240; ++col)
                jpegTarget[(y + row) * 240 + x + col] = bitmap[row * w + col];
        return true;
    }
    display.pushImage(x, y, w, h, bitmap);
    return true;
}
bool validJpeg(const uint8_t *p, uint32_t size) {
    if (size < 4 || p[0] != 0xff || p[1] != 0xd8 ||
        p[size - 2] != 0xff || p[size - 1] != 0xd9) return false;
    uint16_t w = 0, h = 0;
    return TJpgDec.getJpgSize(&w, &h, p, size) == JDR_OK && w && h && w <= 240 && h <= 240;
}
bool parseMedia(const uint8_t *p, uint32_t size, bool anim, Frame *table, uint16_t &count) {
    if (!anim) {
        count = 1;
        table[0] = {0, size, 100};
        return validJpeg(p, size);
    }
    if (size < 12 || memcmp(p, "HCA1", 4) || u16(p + 6) || u32(p + 8) != size) return false;
    count = u16(p + 4);
    if (!count || count > 120) return false;
    uint32_t offset = 12;
    for (uint16_t i = 0; i < count; ++i) {
        if (size - offset < 6) return false;
        uint16_t delayMs = max(uint16_t(30), u16(p + offset));
        uint32_t length = u32(p + offset + 2);
        offset += 6;
        if (length > size - offset || !validJpeg(p + offset, length)) return false;
        table[i] = {offset, length, delayMs};
        offset += length;
    }
    return offset == size;
}
#if !defined(JIANG_NANO)
bool roomForMotion();
bool paintArt(uint16_t *to, int index);
#endif
bool drawFrame(uint16_t index) {
    const Frame &frame = frames[index];
#if !defined(JIANG_NANO)
    // 先在内存里抠好底再上屏，看不到米白底闪一下
    if (roomForMotion() && paintArt(canvas, index)) {
        display.pushImage(0, 0, 240, 240, canvas);
        ++rendered;
        return true;
    }
#endif
    display.startWrite();
    JRESULT result = TJpgDec.drawJpg(0, 0, media + frame.offset, frame.size);
    display.endWrite();
    if (result != JDR_OK) {
        Serial.printf("ERR DECODE frame=%u code=%d\n", index, int(result));
        paused = true;
        return false;
    }
    ++rendered;
    return true;
}
bool roomForMotion() {
    for (uint16_t **p : {&canvas, &artNow, &artBefore})
        if (!*p) *p = static_cast<uint16_t *>(heap_caps_malloc(240 * 240 * 2, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
    return canvas && artNow && artBefore;
}
// 把一枚奖章解到内存里。没有奖章时是空白底
bool paintArt(uint16_t *to, int index) {
    for (int i = 0; i < 240 * 240; ++i) to[i] = PAPER;
    if (index < 0) return true;
    jpegTarget = to;
    JRESULT result = TJpgDec.drawJpg(0, 0, media + frames[index].offset, frames[index].size);
    jpegTarget = nullptr;
#if !defined(JIANG_NANO)
    // 存着的图可能是米白底（以前烧过小方块版），黑底也有压缩留下的杂点，一律抠干净
    static uint16_t *queue = static_cast<uint16_t *>(heap_caps_malloc(240 * 240 * 2, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
    if (queue && result == JDR_OK) clearBackdrop(to, queue);
#endif
    return result == JDR_OK;
}
void redraw();
// 开奖：拉炮、彩纸、奖章升起
bool startParty() {
    if (!roomForMotion() || !paintArt(artNow, media ? frameIndex : -1)) return false;
    party.begin(canvas, artNow, PAPER);
    motion = PARTY; motionFrames = 0; motionFrom = millis();
    return true;
}
// 每次主循环画一帧，中间照常收蓝牙命令
void motionTick() {
    if (motion == STILL || sleeping) return;
    float t = (millis() - motionFrom) / 1000.0f;
    int a = 0, b = 0;
    if (motion == PARTY) {
        if (party.render(t, a, b)) {
            if (b > a) display.pushImage(0, a, 240, b - a, canvas + a * 240);
            ++motionFrames; lastActivityMs = millis();
            return;
        }
    } else if (flip.render(t, a, b)) {
        display.startWrite();
        display.setAddrWindow(a, Flip::Y0, b - a, Flip::Y1 - Flip::Y0);
        for (int y = Flip::Y0; y < Flip::Y1; ++y) display.pushPixels(canvas + y * 240 + a, b - a);
        display.endWrite();
        ++motionFrames;
        return;
    }
    Serial.printf("%s frames=%lu ms=%lu\n", motion == PARTY ? "PARTY" : "FLIP",
                  (unsigned long)motionFrames, (unsigned long)(millis() - motionFrom));
    if (motion == PARTY && !media) { motion = STILL; idlePage(); return; }
    motion = STILL;
    display.pushImage(0, 0, 240, 240, artNow);
    shake.rest(millis());
}
void redraw() {
    if (motion == PARTY) { // 换了方向：先整屏补一次，动画接着放
        display.pushImage(0, 0, 240, 240, canvas);
        return;
    }
    motion = STILL;
    if (!media) { idlePage(); return; }
    display.fillScreen(PAPER);
    drawFrame(frameIndex);
}
void markGallery() {
    gallery = media && mediaAnim && frameCount > 1 && imuReady;
    for (uint16_t i = 0; gallery && i < frameCount; ++i) gallery = frames[i].delay == 65535;
    shake.rest(millis());
}
void nextBadge() {
    uint16_t before = frameIndex;
    frameIndex = (frameIndex + 1) % frameCount;
    if (roomForMotion() && paintArt(artBefore, before) && paintArt(artNow, frameIndex)) {
        memcpy(canvas, artBefore, 240 * 240 * 2);
        flip.begin(canvas, artBefore, artNow, PAPER);
        motion = FLIP; motionFrames = 0; motionFrom = millis();
        ++rendered;
    } else {
        // 没有内存放动画：先熄背光再画，看不到从上往下刷新的过程。
        ledcWrite(0, 255);
        drawFrame(frameIndex);
        setBrightness(brightness);
    }
    Serial.printf("SHAKE badge=%u/%u\n", frameIndex + 1, frameCount);
}
bool imuWriteReg(uint8_t addr, uint8_t reg, uint8_t val) {
    Wire.beginTransmission(addr);
    Wire.write(reg);
    Wire.write(val);
    return Wire.endTransmission(true) == 0;
}
bool imuReadRegs(uint8_t addr, uint8_t reg, uint8_t *buf, size_t len) {
    Wire.beginTransmission(addr);
    Wire.write(reg);
    if (Wire.endTransmission(true) != 0) return false;
    if (Wire.requestFrom(int(addr), int(len)) != int(len)) return false;
    for (size_t i = 0; i < len; ++i) buf[i] = uint8_t(Wire.read());
    return true;
}
void imuInit() {
    Wire.begin(17, 18, 400000);
    static const uint8_t addrs[] = {0x6A, 0x6B};
    imuReady = false;
    imuAddr = 0;
    uint8_t who = 0;
    for (uint8_t addr : addrs) {
        for (int tries = 0; tries < 3; ++tries) {
            if (imuReadRegs(addr, 0x00, &who, 1) && who == 0x05) {
                imuAddr = addr;
                break;
            }
            delay(5);
        }
        if (imuAddr) break;
    }
    if (!imuAddr) {
        Serial.println("IMU NONE");
        return;
    }
    // CTRL1=0x60 地址自增小端；CTRL2=0x16 (±4g 125Hz)；CTRL3=0x46 (陀螺 125Hz)；CTRL5=0x00；CTRL7=0x03 启用六轴。
    bool ok = imuWriteReg(imuAddr, 0x02, 0x60) &&
              imuWriteReg(imuAddr, 0x03, 0x16) &&
              imuWriteReg(imuAddr, 0x04, 0x46) &&
              imuWriteReg(imuAddr, 0x06, 0x00) &&
              imuWriteReg(imuAddr, 0x08, 0x03);
    if (!ok) {
        Serial.println("IMU NONE");
        return;
    }
    imuReady = true;
    imuHasBase = false;
    delay(20);
    Serial.printf("IMU OK QMI8658 addr=0x%02x who=0x%02x\n", imuAddr, who);
}
void enterSleep() {
    sleeping = true;
    // GPIO46 低电平有效，255 为全灭；不改动用户 brightness。
    ledcWrite(0, 255);
    display.writecommand(0x28);
    display.writecommand(0x10);
    // 同步熄灭 RGB，不改动 userColor。
    pixels.fill(0);
    pixels.show();
    Serial.println("DISPLAY SLEEP");
}
void wakeScreen(const char *reason) {
    lastActivityMs = millis();
    if (!sleeping) return;
    sleeping = false;
    display.writecommand(0x11);
    delay(120);
    display.writecommand(0x29);
    redraw();
    if (media && mediaAnim) nextFrame = millis() + frames[frameIndex].delay;
    setBrightness(brightness);
    setColor(userColor);
    shake.rest(millis());
    Serial.printf("DISPLAY WAKE reason=%s\n", reason);
}
void imuPoll() {
    if (!imuReady || receiving) return;
    uint32_t now = millis();
    if (uint32_t(now - lastImuPollMs) < 20) return;
    bool gap = imuHasBase && uint32_t(now - lastImuPollMs) > 500;
    lastImuPollMs = now;
    uint8_t raw[12];
    if (!imuReadRegs(imuAddr, 0x35, raw, sizeof(raw))) return;
    int16_t s[6];
    for (int i = 0; i < 6; ++i) s[i] = int16_t(u16(raw + i * 2));
    if (!imuHasBase || gap) {
        for (int i = 0; i < 3; ++i) {
            imuBaseA[i] = float(s[i]);
            imuBaseG[i] = float(s[i + 3]);
        }
        imuHasBase = true;
        return;
    }
    float hpAcc = fabsf(float(s[0]) - imuBaseA[0]) +
                  fabsf(float(s[1]) - imuBaseA[1]) +
                  fabsf(float(s[2]) - imuBaseA[2]);
    float hpGyro = fabsf(float(s[3]) - imuBaseG[0]) +
                   fabsf(float(s[4]) - imuBaseG[1]) +
                   fabsf(float(s[5]) - imuBaseG[2]);
    constexpr float ALPHA = 0.04f; // 20 ms 一次，和原来 50 ms 配 0.1 的快慢一样
    for (int i = 0; i < 3; ++i) {
        imuBaseA[i] += (float(s[i]) - imuBaseA[i]) * ALPHA;
        imuBaseG[i] += (float(s[i + 3]) - imuBaseG[i]) * ALPHA;
    }
    if (hpAcc >= IMU_ACC_THRESH || hpGyro >= IMU_GYRO_THRESH) {
        wakeScreen("imu");
    }
    if (gallery && !sleeping && motion == STILL && shake.feed(s, now)) nextBadge();
}
// 传图时要快，平时放慢省手机电。数值按苹果配件指南（超时 6～18 秒，否则 iPhone 会拒绝）：单位 1.25 ms，超时单位 10 ms。
void linkSpeed(bool fast) {
    if (!linked || connParamsUpdated == fast) return;
    connParamsUpdated = fast;
    if (fast) server->updateConnParams(connHandle, 12, 12, 0, 600);  // 15 ms
    else server->updateConnParams(connHandle, 72, 84, 0, 600);       // 90～105 ms
}
void abortTransfer() {
    // 先封闭回调写入，再释放 PSRAM，回调绝不持有悬空缓冲地址。
    portENTER_CRITICAL(&mux);
    accepting = false;
    uint8_t *old = incoming;
    incoming = nullptr;
    receiving = false;
    callbackError = nullptr;
    portEXIT_CRITICAL(&mux);
    free(old);
    binaryRemaining = 0;
    setColor(userColor);
    linkSpeed(false);
}
void fail(const char *code, Channel channel) {
    abortTransfer();
    reply(String("ERR ") + code, channel);
}
void removeFile(const char *path) {
    if (SPIFFS.exists(path)) SPIFFS.remove(path);
}
bool storeMedia(const char *path, const char *other) {
    File file = SPIFFS.open(TEMP, FILE_WRITE);
    if (!file) return false;
    size_t written = file.write(incoming, total);
    file.flush();
    file.close();
    if (written != total) { removeFile(TEMP); return false; }
    // SPIFFS 不覆盖已有文件。保留前版直到新文件改名完成，掉电时可恢复。
    removeFile(PREVIOUS);
    if (SPIFFS.exists(path) && !SPIFFS.rename(path, PREVIOUS)) return false;
    if (!SPIFFS.rename(TEMP, path)) {
        if (SPIFFS.exists(PREVIOUS)) SPIFFS.rename(PREVIOUS, path);
        return false;
    }
    removeFile(PREVIOUS);
    removeFile(other);
    return true;
}
bool sameFrame(const uint8_t *a, const Frame &x, const uint8_t *b, const Frame &y) {
    return x.size == y.size && !memcmp(a + x.offset, b + y.offset, x.size);
}
void finish(Channel channel) {
    if (!receiving || channel != owner) { reply("ERR STATE", channel); return; }
    portENTER_CRITICAL(&mux);
    accepting = false;
    uint32_t got = received;
    portEXIT_CRITICAL(&mux);
    if (got != total) { fail("LEN", channel); return; }
    if (crc32(incoming, total) != expectedCrc) { fail("CRC", channel); return; }
    Frame newFrames[120];
    uint16_t count;
    if (!parseMedia(incoming, total, incomingAnim, newFrames, count)) {
        fail(incomingAnim ? "HCA1" : "JPEG", channel); return;
    }
    if (!storeMedia(incomingAnim ? ANIM : IMAGE, incomingAnim ? IMAGE : ANIM)) {
        fail("FS", channel); return;
    }
    // 和原来存着的比，找出第一枚没见过的：那就是新得的奖章
    int fresh = -1, shown = 0;
    if (incomingAnim) {
        for (uint16_t i = 0; i < count && fresh < 0; ++i) {
            bool known = false;
            for (uint16_t k = 0; media && mediaAnim && k < frameCount && !known; ++k)
                known = sameFrame(incoming, newFrames[i], media, frames[k]);
            if (!known && newFrames[i].delay == 65535) fresh = i;
        }
        // 戴上后 App 会换个顺序重传。动画还在放的话，停在同一枚上
        for (uint16_t i = 0; motion == PARTY && media && i < count; ++i)
            if (sameFrame(incoming, newFrames[i], media, frames[frameIndex])) shown = i;
    }
    bool keepParty = motion == PARTY && fresh < 0 && media;
    if (!keepParty) motion = STILL;
    free(media);
    media = incoming;
    mediaSize = total;
    mediaAnim = incomingAnim;
    memcpy(frames, newFrames, count * sizeof(Frame));
    frameCount = count;
    frameIndex = fresh >= 0 ? fresh : shown;
    portENTER_CRITICAL(&mux);
    incoming = nullptr;
    receiving = false;
    portEXIT_CRITICAL(&mux);
    paused = false;
    if (!own) { own = true; prefs.putBool("own", true); }
    markGallery();
    setColor(userColor);
    bool play = fresh >= 0 && startParty(); // 先开始再亮屏，免得提前露出奖章
    wakeScreen(channel == BLE ? "ble" : "usb");
    if (play) motionFrom = millis();
    nextFrame = millis() + frames[frameIndex].delay;
    if (!play && !keepParty) display.fillScreen(PAPER);
    if (!play && !keepParty && !drawFrame(frameIndex)) { reply("ERR DECODE", channel); linkSpeed(false); return; }
    reply(String("OK ") + (mediaAnim ? "ANIM" : "IMAGE") + " bytes=" + mediaSize +
          " frames=" + frameCount + " crc=PASS file=" + (mediaAnim ? ANIM : IMAGE) + " decode=OK", channel);
    linkSpeed(false);
}
void command(const char *text, Channel channel) {
    if (!strcmp(text, "INFO")) {
        char buf[448];
        snprintf(buf, sizeof(buf), "{\"chip\":\"ESP32-S3\",\"model\":\"%s\",\"fw\":3,\"psram_free\":%u,\"mode\":\"%s\","
                 "\"frames\":%u,\"rot\":%u,\"bl\":%u,\"rgb\":\"%06lX\",\"ble\":\"%s\","
                 "\"paused\":%s,\"rendered\":%lu,\"bytes\":%lu,\"uptime_ms\":%lu,"
                 "\"sleep_s\":%u,\"sleeping\":%s,\"imu\":%s}",
                 MODEL, ESP.getFreePsram(), media ? (mediaAnim ? "anim" : "image") : "idle",
                 media ? frameCount : 0, rotation, brightness, (unsigned long)color,
                 linked ? "connected" : "advertising", paused ? "true" : "false",
                 (unsigned long)rendered, (unsigned long)mediaSize, (unsigned long)millis(),
                 sleepTimeoutSec, sleeping ? "true" : "false", imuReady ? "true" : "false");
        reply(buf, channel);
        // App 连上后第一件事就是发 INFO，当作配对完成。USB 来问的不算。
        if (channel == BLE && !met) {
            met = true; prefs.putBool("met", true);
            if (!media && !sleeping) { lastActivityMs = millis(); idlePage(); }
        }
        return;
    }
    const char *wakeReason = channel == BLE ? "ble" : "usb";
    bool startAnim = !strncmp(text, "START_ANIM ", 11);
    if (startAnim || !strncmp(text, "START ", 6)) {
        if (receiving) { reply("ERR BUSY", channel); return; }
        unsigned long bytes, crc;
        char tail;
        if (sscanf(text + (startAnim ? 11 : 6), "%lu %lx %c", &bytes, &crc, &tail) != 2 ||
            !bytes || bytes > (startAnim ? MAX_ANIM : MAX_IMAGE)) { reply("ERR SIZE", channel); return; }
        if (!fsReady) { reply("ERR FS", channel); return; }
        uint8_t *buffer = static_cast<uint8_t *>(heap_caps_malloc(bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
        if (!buffer) { reply("ERR PSRAM", channel); return; }
        owner = channel;
        incomingAnim = startAnim;
        total = bytes;
        expectedCrc = crc;
        progressMark = 0;
        portENTER_CRITICAL(&mux);
        incoming = buffer;
        received = 0;
        callbackError = nullptr;
        receiving = accepting = true;
        portEXIT_CRITICAL(&mux);
        wakeScreen(wakeReason);
        lastRx = millis();
        if (channel == BLE) {
            linkSpeed(true);
            uint16_t mtu = server->getPeerMTU(connHandle);
            bleChunk = min(uint16_t(500), uint16_t(mtu > 3 ? mtu - 3 : 20));
        }
        reply(String("READY ") + (channel == USB ? 4096 : bleChunk), channel); return;
    }
    if (!strcmp(text, "END")) { finish(channel); return; }
    if (receiving && channel != owner) { reply("ERR BUSY", channel); return; }
    if (!strcmp(text, "ABORT")) { abortTransfer(); wakeScreen(wakeReason); reply("OK ABORT", channel); return; }
    if (!strcmp(text, "PAUSE") || !strcmp(text, "RESUME")) {
        paused = !strcmp(text, "PAUSE");
        nextFrame = millis();
        wakeScreen(wakeReason);
        reply(paused ? "OK PAUSE" : "OK RESUME", channel); return;
    }
    // 重放一次开奖动画，试效果用。没有奖章也能放，只有彩纸
    if (!strcmp(text, "PARTY")) {
        if (receiving) { reply("ERR BUSY", channel); return; }
        motion = STILL;
        bool ok = startParty();
        wakeScreen(wakeReason);
        motionFrom = millis();
        reply(ok ? "OK PARTY" : "ERR PSRAM", channel); return;
    }
    if (!strcmp(text, "CLEAR")) {
        abortTransfer();
        motion = STILL;
        removeFile(IMAGE); removeFile(ANIM); removeFile(PREVIOUS); removeFile(TEMP);
        free(media); media = nullptr; mediaSize = frameCount = frameIndex = 0; paused = gallery = false;
        met = own = false; prefs.putBool("met", false); prefs.putBool("own", false); // 取消配对
        if (sleeping) wakeScreen(wakeReason);
        else { lastActivityMs = millis(); idlePage(); }
        reply("OK CLEAR", channel); return;
    }
    unsigned int value;
    char extra;
    if (sscanf(text, "CFG ROT %u %c", &value, &extra) == 1 && value <= 7) {
        setRotation(uint8_t(value)); prefs.putUChar("rot", rotation);
        if (sleeping) wakeScreen(wakeReason);
        else { lastActivityMs = millis(); redraw(); }
        reply(String("OK ROT ") + rotation, channel); return;
    }
    if (sscanf(text, "CFG BL %u %c", &value, &extra) == 1 && value <= 100) {
        brightness = uint8_t(value); prefs.putUChar("bl", brightness);
        if (sleeping) wakeScreen(wakeReason);
        else { lastActivityMs = millis(); setBrightness(brightness); }
        reply(String("OK BL ") + brightness, channel); return;
    }
    if (sscanf(text, "CFG SLEEP %u %c", &value, &extra) == 1 && value <= 3600) {
        sleepTimeoutSec = uint16_t(value); prefs.putUShort("sleep", sleepTimeoutSec);
        wakeScreen(wakeReason);
        reply(String("OK SLEEP ") + sleepTimeoutSec, channel); return;
    }
    if (!strncmp(text, "CFG RGB ", 8) && strlen(text + 8) == 6) {
        for (const char *digit = text + 8; *digit; ++digit) {
            if (!isxdigit(static_cast<unsigned char>(*digit))) { reply("ERR COMMAND", channel); return; }
        }
        char *end;
        unsigned long rgb = strtoul(text + 8, &end, 16);
        if (!*end) {
            userColor = rgb;
            wakeScreen(wakeReason);
            setColor(userColor);
            reply(String("OK RGB ") + (text + 8), channel); return;
        }
    }
    reply("ERR COMMAND", channel);
}
class ServerCallbacks : public NimBLEServerCallbacks {
    void onConnect(NimBLEServer *, ble_gap_conn_desc *desc) override {
        connHandle = desc->conn_handle; ++session; greeted = false; linkedMs = millis(); linked = true;
        connParamsUpdated = false;
        connLogHandle = desc->conn_handle;
        connLogItvl = desc->conn_itvl;
        connLogPending = true;
    }
    void onDisconnect(NimBLEServer *, ble_gap_conn_desc *desc) override {
        linked = false; disconnectPending = true;
        discLogHandle = desc->conn_handle;
        discLogItvl = desc->conn_itvl;
        portENTER_CRITICAL(&mux);
        if (owner == BLE) accepting = false;
        portEXIT_CRITICAL(&mux);
    }
    void onMTUChange(uint16_t mtu, ble_gap_conn_desc *) override {
        mtuLogValue = mtu;
        mtuLogPending = true;
    }
};
class ControlCallbacks : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic *characteristic) override {
        std::string value = characteristic->getValue();
        Command entry = {};
        entry.session = session; greeted = true;
        if (value.empty() || value.size() >= sizeof(entry.text) || value.find('\0') != std::string::npos) {
            callbackError = "COMMAND"; return;
        }
        memcpy(entry.text, value.data(), value.size());
        if (value == "END" || value == "ABORT") {
            portENTER_CRITICAL(&mux);
            if (owner == BLE) accepting = false;
            portEXIT_CRITICAL(&mux);
        }
        if (xQueueSend(commands, &entry, 0) != pdTRUE) callbackError = "QUEUE";
    }
};
class DataCallbacks : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic *characteristic) override {
        std::string value = characteristic->getValue();
        portENTER_CRITICAL(&mux);
        if (!accepting || owner != BLE) callbackError = "STATE";
        else if (value.empty() || value.size() > bleChunk || value.size() > total - received) {
            callbackError = "LEN"; accepting = false;
        } else {
            memcpy(incoming + received, value.data(), value.size());
            received += value.size();
        }
        portEXIT_CRITICAL(&mux);
    }
};
ServerCallbacks serverCallbacks;
ControlCallbacks controlCallbacks;
DataCallbacks dataCallbacks;
void serialPoll() {
    // 每次循环有读取预算，让动画与 BLE 控制继续获得执行时间。
    for (size_t budget = 0; budget < 8192 && Serial.available(); ++budget) {
        int byte = Serial.read();
        lastRx = millis();
        if (binaryRemaining) {
            incoming[received++] = uint8_t(byte);
            if (!--binaryRemaining) reply(String("ACK ") + received + "/" + total, USB);
            continue;
        }
        if (byte == '\r') continue;
        if (byte != '\n') {
            if (lineUsed + 1 < sizeof(serialLine)) serialLine[lineUsed++] = char(byte);
            else lineOverflow = true;
            continue;
        }
        serialLine[lineUsed] = 0;
        if (lineOverflow) reply("ERR COMMAND", USB);
        else if (!strncmp(serialLine, "BIN ", 4)) {
            unsigned long length; char extra;
            if (!receiving || owner != USB) reply("ERR STATE", USB);
            else if (sscanf(serialLine + 4, "%lu %c", &length, &extra) != 1 || !length ||
                     length > 4096 || length > total - received) fail("LEN", USB);
            else binaryRemaining = length;
        } else if (lineUsed) command(serialLine, USB);
        lineUsed = 0; lineOverflow = false;
    }
}
void restore() {
    // 仅在替换中断且正式文件缺失时恢复前版，并据魔数辨别图片或动图。
    if (SPIFFS.exists(PREVIOUS) && SPIFFS.exists(TEMP)) {
        File old = SPIFFS.open(PREVIOUS);
        char magic[4] = {}; old.readBytes(magic, 4); old.close();
        const char *path = !memcmp(magic, "HCA1", 4) ? ANIM : IMAGE;
        if (!SPIFFS.exists(path)) SPIFFS.rename(PREVIOUS, path);
    }
    removeFile(TEMP); removeFile(PREVIOUS);
    const char *path = SPIFFS.exists(ANIM) ? ANIM : IMAGE;
    if (!own || !SPIFFS.exists(path)) { idlePage(); return; }
    File file = SPIFFS.open(path);
    uint32_t size = file.size();
    bool anim = !strcmp(path, ANIM);
    if (!size || size > (anim ? MAX_ANIM : MAX_IMAGE)) { file.close(); idlePage(); return; }
    media = static_cast<uint8_t *>(heap_caps_malloc(size, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
    if (!media) { file.close(); idlePage(); return; }
    size_t read = file.read(media, size); file.close();
    if (read != size || !parseMedia(media, size, anim, frames, frameCount)) {
        free(media); media = nullptr; frameCount = 0; idlePage(); Serial.println("ERR RESTORE"); return;
    }
    mediaSize = size; mediaAnim = anim; paused = false; frameIndex = 0; markGallery();
    display.fillScreen(PAPER); nextFrame = millis() + frames[0].delay;
    bool ok = drawFrame(0);
    Serial.printf("RESTORE mode=%s frames=%u bytes=%lu decode=%s\n", anim ? "anim" : "image",
                  frameCount, (unsigned long)size, ok ? "OK" : "FAIL");
}
// 保证随时连得上。
void keepReachable() {
    uint32_t now = millis();
    if (now - advertiseCheckMs < 1000) return;
    advertiseCheckMs = now;
    if (linked) {
        // 连上 10 秒还没说过话，多半是对方卡住了，放开让它重来。
        if (!greeted && int32_t(now - linkedMs) > 10000) { Serial.println("BLE IDLE LINK"); server->disconnect(connHandle); }
    } else if (!NimBLEDevice::getAdvertising()->isAdvertising()) {
        NimBLEDevice::getAdvertising()->start();
        Serial.println("BLE ADVERTISING AGAIN");
    }
}
} // namespace

void ble_image_s3_begin() {
    // HWCDC 默认队列仅 256 字节；完整 BIN 帧在主循环处理前必须能被接住。
    Serial.setRxBufferSize(8192);
    Serial.begin(115200);
    // HWCDC 无主机时也正常开机，不等待电脑连接。
    delay(300);
    Serial.printf("BOOT ESP32-S3 BLE Img flash=%u psram=%u free=%u\n",
                  ESP.getFlashChipSize(), ESP.getPsramSize(), ESP.getFreePsram());
    prefs.begin("ble-studio", false);
    rotation = prefs.getUChar("rot", MIRROR); brightness = prefs.getUChar("bl", DEFAULT_BL);
    sleepTimeoutSec = prefs.getUShort("sleep", 60);
    met = prefs.getBool("met", false); own = prefs.getBool("own", false);
    if (rotation > 7) rotation = MIRROR;
    if (brightness > 100) brightness = DEFAULT_BL;
    if (sleepTimeoutSec > 3600) sleepTimeoutSec = 60;
    pinMode(46, OUTPUT); digitalWrite(46, HIGH);
    display.begin(); display.fillScreen(TFT_BLACK); setRotation(rotation);
    // display.begin() 会重设 TFT_BL 为普通输出，须在其后再绑定 LEDC 调光。
    ledcSetup(0, 5000, 8); ledcAttachPin(46, 0); setBrightness(brightness);
    pixels.begin(); setColor(userColor);
    imuInit();
    TJpgDec.setJpgScale(1); TJpgDec.setSwapBytes(false); TJpgDec.setCallback(jpegOutput);
    display.setSwapBytes(true);
    Serial.printf("SCREEN OK ST7789 240x240 rot=%u bl=%u RGB=39x2\n", rotation, brightness);
    Serial.println("SPIFFS MOUNT START");
    fsReady = SPIFFS.begin(false);
    if (!fsReady) {
        Serial.println("SPIFFS FORMAT START");
        bool formatted = SPIFFS.format();
        Serial.printf("SPIFFS FORMAT %s\n", formatted ? "OK" : "FAIL");
        if (formatted) fsReady = SPIFFS.begin(false);
    }
    Serial.printf("SPIFFS %s total=%u used=%u\n", fsReady ? "OK" : "FAIL", SPIFFS.totalBytes(), SPIFFS.usedBytes());
    if (fsReady) restore(); else idlePage();
    commands = xQueueCreate(8, sizeof(Command));
    NimBLEDevice::init(DEVICE_NAME); NimBLEDevice::setMTU(517);
    server = NimBLEDevice::createServer(); server->setCallbacks(&serverCallbacks);
    NimBLEService *service = server->createService(SERVICE);
    control = service->createCharacteristic(CONTROL, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::NOTIFY);
    control->setCallbacks(&controlCallbacks);
    NimBLECharacteristic *dataChar = service->createCharacteristic(DATA, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
    dataChar->setCallbacks(&dataCallbacks);
    bool svcOk = service->start();
    server->start();
    Serial.printf("BLE GATT svc_start=%d svc_hdl=%u ctrl_hdl=%u data_hdl=%u\n",
                  svcOk ? 1 : 0, service->getHandle(), control->getHandle(), dataChar->getHandle());
    NimBLEAdvertising *advertising = NimBLEDevice::getAdvertising();
    // 广播里放这一款自己的 ID，iOS 选择框靠它分清两款；通用的服务 UUID 放扫描回应里。连上后的服务两款相同。
    NimBLEAdvertisementData own, shared;
    own.setFlags(BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP);
    own.setCompleteServices(NimBLEUUID(PRODUCT)); own.setName(DEVICE_NAME);   // 3 + 18 + 9 字节，上限 31
    shared.setCompleteServices(NimBLEUUID(SERVICE));
    advertising->setScanResponse(true);
    advertising->setAdvertisementData(own); advertising->setScanResponseData(shared);
    advertising->setMinInterval(32); advertising->setMaxInterval(32); // 20 ms，苹果建议值，一拿近就能发现
    advertising->start();
    sleeping = false;
    lastActivityMs = millis();
    lastImuPollMs = lastActivityMs;
    Serial.printf("BLE ADVERTISING %s; USB READY\n", DEVICE_NAME);
}
void ble_image_s3_loop() {
    if (connLogPending) {
        connLogPending = false;
        Serial.printf("BLE EVT CONNECT handle=%u itvl=%u\n", connLogHandle, connLogItvl);
    }
    if (mtuLogPending) {
        mtuLogPending = false;
        Serial.printf("BLE EVT MTU value=%u\n", mtuLogValue);
    }
    if (disconnectPending) {
        disconnectPending = false;
        Serial.printf("BLE EVT DISCONNECT handle=%u itvl=%u\n", discLogHandle, discLogItvl);
        if (receiving && owner == BLE) abortTransfer();
        NimBLEDevice::getAdvertising()->start();
        Serial.printf("BLE ADVERTISING %s\n", DEVICE_NAME);
    }
    const char *error;
    portENTER_CRITICAL(&mux);
    error = callbackError; callbackError = nullptr;
    portEXIT_CRITICAL(&mux);
    if (error) { if (receiving && owner == BLE) fail(error, BLE); else reply(String("ERR ") + error, BLE); }
    Command entry;
    while (xQueueReceive(commands, &entry, 0) == pdTRUE)
        if (linked && entry.session == session) command(entry.text, BLE);
    keepReachable();
    serialPoll();
    portENTER_CRITICAL(&mux);
    uint32_t got = received;
    portEXIT_CRITICAL(&mux);
    if (receiving && owner == BLE && got != progressMark) {
        lastRx = millis();
        if (got - progressMark >= 8192 || got == total) {
            progressMark = got; reply(String("PROG ") + got + " " + total, BLE);
        }
    }
    if (receiving && millis() - lastRx > 15000) fail("TIMEOUT", owner);
    imuPoll();
    motionTick();
    if (imuReady && sleepTimeoutSec > 0 && !sleeping && !receiving &&
        uint32_t(millis() - lastActivityMs) >= uint32_t(sleepTimeoutSec) * 1000UL) {
        enterSleep();
    }
    if (!sleeping && !receiving && media && mediaAnim && motion == STILL && !gallery && !paused && int32_t(millis() - nextFrame) >= 0) {
        frameIndex = (frameIndex + 1) % frameCount;
        // delay 表示帧起点间隔，解码时间计入这一间隔。
        nextFrame = millis() + frames[frameIndex].delay;
        drawFrame(frameIndex);
    }
    if (!receiving) delay(1); else yield();
}
#endif
