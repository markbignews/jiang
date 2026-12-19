#pragma once
// 摇一摇换奖章：像翻硬币，绕竖轴转半圈，转到侧面时换成下一枚，慢慢停正。不依赖 Arduino。
#include <math.h>
#include <stdint.h>
#pragma GCC push_options
#pragma GCC optimize("O3")

class Flip {
public:
    static constexpr int N = 240;
    static constexpr float LENGTH = 0.65f;
    // 奖章在整屏图里占的范围，外面都是底色，不用刷
    static constexpr int X0 = 20, X1 = 220, Y0 = 14, Y1 = 222;

    void begin(uint16_t *screen, const uint16_t *before, const uint16_t *after, uint16_t paper) {
        fb = screen; from = before; to = after; bg = paper;
        left = X0; right = X1;
    }
    // 画出第 t 秒。x0、x1 是这一帧要刷的列，行固定是 Y0～Y1。返回 false 表示停正了
    bool render(float t, int &x0, int &x1) {
        if (t >= LENGTH) return false;
        // 摇的力道还在，所以起得快，收得慢
        float p = powf(t / LENGTH, 1.25f), q = 1 - p, turn = float(M_PI) * (1 - q * q * q);
        const uint16_t *art = turn < float(M_PI_2) ? from : to;
        float wide = fabsf(cosf(turn)), deep = sinf(turn) * (turn < float(M_PI_2) ? 1 : -1);
        if (wide < 0.03f) wide = 0.03f;
        int half = int(100 * wide) + 2, l = 120 - half, r = 120 + half;
        if (l < X0) l = X0;
        if (r > X1) r = X1;
        x0 = l < left ? l : left; x1 = r > right ? r : right;
        left = l; right = r;
        for (int x = x0; x < x1; ++x) {
            float u = (x - 119.5f) / wide;
            int sx = int(u + 120);
            bool in = sx >= X0 && sx < X1;
            // 转向你的一边高一点，转过去的一边矮一点
            float grow = 1 + deep * u * 0.0011f;
            int32_t dv = int32_t(65536 / grow), v = int32_t((119.5f + (Y0 - 119.5f) / grow) * 65536) + 32768;
            for (int y = Y0; y < Y1; ++y, v += dv) {
                int sy = v >> 16;
                fb[y * N + x] = in && sy >= 0 && sy < N ? art[sy * N + sx] : bg;
            }
        }
        return true;
    }

private:
    uint16_t *fb = nullptr; const uint16_t *from = nullptr, *to = nullptr; uint16_t bg = 0;
    int left = X0, right = X1;
};
#pragma GCC pop_options
