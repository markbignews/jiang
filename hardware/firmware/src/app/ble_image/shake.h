#pragma once
// 摇一摇识别。只用加速度，不依赖 Arduino，方便在电脑上测。
// 来回摇两下才算：方向要反复 4 次，每次间隔 40～400 ms，力度超过 0.9 g。
// 拿起、放下、磕一下桌子都不会连续反向，所以不算。
#include <math.h>
#include <stdint.h>

class ShakeDetector {
public:
    static constexpr float LSB_PER_G = 8192.0f; // QMI8658 ±4g
    static constexpr float PEAK = 0.9f * LSB_PER_G;
    static constexpr uint32_t MIN_GAP = 40, MAX_GAP = 400, REST = 800;
    static constexpr uint8_t SWINGS = 4;

    // 清掉进度，并在 REST 毫秒内不再识别。刚唤醒时也调，避免拿起来就换
    void rest(uint32_t now) { count = 0; resting = true; restFrom = now; }

    // 大约每 20 ms 喂一次。返回 true 表示摇了一次
    bool feed(const int16_t a[3], uint32_t now) {
        if (!ready || now - last > 200) {
            for (int i = 0; i < 3; ++i) base[i] = a[i];
            ready = true; last = now; count = 0;
            return false;
        }
        last = now;
        float d[3], len = 0, dot = 0;
        for (int i = 0; i < 3; ++i) {
            d[i] = a[i] - base[i];
            base[i] += d[i] * 0.04f; // 慢慢跟着重力方向走
            len += d[i] * d[i];
            dot += d[i] * peak[i];
        }
        if (resting) {
            if (now - restFrom < REST) return false;
            resting = false;
        }
        if (count && now - peakAt > MAX_GAP) count = 0;
        if (len < PEAK * PEAK) return false;
        if (count && (dot >= 0 || now - peakAt < MIN_GAP)) return false;
        for (int i = 0; i < 3; ++i) peak[i] = d[i];
        peakAt = now;
        if (++count < SWINGS) return false;
        rest(now);
        return true;
    }

private:
    float base[3] = {}, peak[3] = {};
    uint32_t last = 0, peakAt = 0, restFrom = 0;
    uint8_t count = 0;
    bool ready = false, resting = false;
};
