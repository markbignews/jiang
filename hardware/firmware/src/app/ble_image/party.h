#pragma once
// 开奖动画：两个拉炮伸进来，一响，奖章转着升起，118 片彩纸炸开飘落，5 秒。
// 路线和 iOS 的 Confetti.swift 逐片相同，改一边要改另一边。不依赖 Arduino，方便在电脑上出图检查。
#include <math.h>
#include <stdint.h>
#include <string.h>
#include "party_tube.h"
#pragma GCC push_options
#pragma GCC optimize("O3")

class Party {
public:
    static constexpr int N = 240, COUNT = 118;
    static constexpr float LENGTH = 5.0f, BANG = 0.42f, RISE = 1.15f;

    // screen 和 badge 都是 240×240 的 RGB565。badge 是已经画好的奖章整屏图
    void begin(uint16_t *screen, const uint16_t *badge, uint16_t paper) {
        fb = screen; medal = badge; bg = paper;
        for (int i = 0; i < COUNT; ++i) make(i);
        step = 0; settled = false;
        for (int i = 0; i < N * N; ++i) fb[i] = bg;
        top = 0; bottom = N; // 第一帧整屏刷
    }
    // 画出第 t 秒。返回 false 表示放完了；y0、y1 是这一帧要送去屏幕的行
    bool render(float t, int &y0, int &y1) {
        if (t >= LENGTH) return false;
        int oldTop = top, oldBottom = bottom;
        top = N; bottom = 0;
        float up = (t - BANG) / RISE;
        if (up > 0 && !settled) {
            lift(up);
            if (up >= 1) settled = true;
            oldTop = 0; oldBottom = N;
        } else if (oldBottom > oldTop) {
            if (settled) memcpy(fb + oldTop * N, medal + oldTop * N, size_t(oldBottom - oldTop) * N * 2);
            else for (int i = oldTop * N; i < oldBottom * N; ++i) fb[i] = bg;
        }
        advance(int(lroundf(t * 60)));
        fade = clamp((LENGTH - t) / 0.5f);
        tubes(t);
        for (int i = 0; i < COUNT; ++i) draw(pieces[i]);
        y0 = top < oldTop ? top : oldTop;
        y1 = bottom > oldBottom ? bottom : oldBottom;
        return true;
    }

private:
    enum Kind : uint8_t { RECT, CURL, DOT, STAR };
    struct Piece {
        Kind kind; uint16_t color; bool out;
        float size, spin, flip, phase, late, drag, fall, swing, shift, x, y, vx, vy, age;
    } pieces[COUNT];
    uint16_t *fb = nullptr; const uint16_t *medal = nullptr; uint16_t bg = 0;
    int step = 0, top = 0, bottom = N;
    bool settled = false;
    float fade = 1;
    // 手机上横向以屏宽为准，这里屏幕是方的：同样取 min(宽, 高×0.9)
    static constexpr float U = N * 0.9f;
    static constexpr uint16_t INK = 0x18C3; // #1e1b18

    static float clamp(float v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
    static float random(double s) {
        double v = sin(s * 127.1 + 311.7) * 43758.5453;
        return float(v - floor(v));
    }
    void make(int i) {
        static const uint16_t paper[] = {0xE329, 0xF5A7, 0x7D91, 0x6D39, 0xED15, 0xFFBB};
        auto r = [i](int k) { return random(double(i) * 9.7 + k); };
        Piece &p = pieces[i];
        float side = i % 2 ? 1 : -1;
        float angle = (-0.12f + r(1) * 1.02f) * side, speed = 1.5f + r(2) * 2.5f;
        p.late = r(3) * 0.09f;
        float k = r(4);
        p.kind = k < 0.5f ? RECT : k < 0.68f ? CURL : k < 0.86f ? DOT : STAR;
        p.drag = p.kind == CURL ? 3.1f : 2.5f + r(5) * 0.9f;
        p.fall = (p.kind == CURL ? 0.24f : 0.27f) + r(6) * 0.17f;
        p.swing = 2.2f + r(7) * 2; p.shift = r(8) * 6;
        p.color = paper[int(r(9) * 6)];
        p.size = 0.026f + r(10) * 0.02f;
        p.spin = (r(11) - 0.5f) * 9; p.flip = 3 + r(12) * 6; p.phase = r(13) * 6;
        p.x = -side * 0.4f; p.y = 0.31f;
        p.vx = sinf(angle) * speed; p.vy = -cosf(angle) * speed;
        p.age = 0; p.out = false;
    }
    void advance(int target) {
        constexpr float d = 1.0f / 60;
        for (; step <= target; ++step)
            for (Piece &p : pieces) {
                float t = step * d - BANG - p.late;
                if (t <= 0) continue;
                p.vx -= p.vx * p.drag * d;
                p.vy += (p.fall * (1 + 2.2f * (t > 2.3f ? t - 2.3f : 0)) - p.vy) * p.drag * d;
                p.x += (p.vx + sinf(t * p.swing + p.shift) * 0.13f * (t < 1 ? t : 1)) * d;
                p.y += p.vy * d;
                p.age = t; p.out = true;
            }
    }
    void touch(int y0, int y1) { if (y0 < top) top = y0; if (y1 > bottom) bottom = y1; }
    static uint16_t mix(uint16_t under, uint16_t over, float a) {
        uint32_t k = uint32_t(a * 32 + 0.5f);
        if (k >= 32) return over;
        uint32_t u = (under | uint32_t(under) << 16) & 0x07E0F81F;
        uint32_t o = (over | uint32_t(over) << 16) & 0x07E0F81F;
        u = (u + (((o - u) * k) >> 5)) & 0x07E0F81F;
        return uint16_t(u | u >> 16);
    }
    void put(int x, int y, uint16_t c, float a) {
        uint16_t &p = fb[y * N + x];
        p = mix(p, c, a * fade);
    }
    // 奖章从下面转一圈升到中间
    void lift(float p) {
        p = clamp(p);
        float k = 1 - powf(1 - p, 3.2f), s = 0.25f + 0.75f * k;
        float sx = s * fabsf(cosf((1 - k) * 6.2832f)), cy = 120 + (1 - k) * 95;
        if (sx < 0.05f) sx = 0.05f;
        int16_t from[N];
        for (int x = 0; x < N; ++x) {
            float u = (x - 119.5f) / sx + 119.5f;
            from[x] = u >= 0 && u < N ? int16_t(u) : -1;
        }
        for (int y = 0; y < N; ++y) {
            uint16_t *to = fb + y * N;
            float v = (y - cy + 0.5f) / s + 119.5f;
            const uint16_t *line = v >= 0 && v < N ? medal + int(v) * N : nullptr;
            for (int x = 0; x < N; ++x) to[x] = line && from[x] >= 0 ? line[from[x]] : bg;
        }
    }
    void tubes(float t) {
        float gone = clamp((t - 1.25f) / 0.45f);
        if (gone >= 1) return;
        float e = (t / 0.22f < 1 ? t / 0.22f : 1) - 1;
        float enter = 1 + 2.4f * e * e * e + 1.4f * e * e;
        float out = (1 - enter) * 0.35f + gone * gone * 0.5f;
        float shake = t > 0.2f && t < BANG ? sinf(t * 95) * 0.035f : 0;
        float kick = t > BANG ? expf(-(t - BANG) * 9) * 0.055f : 0;
        float squeeze = t > BANG - 0.12f && t < BANG ? 0.93f : 1;
        float w = 0.2f * U, tall = w * 1.4f;
        for (int side = -1; side <= 1; side += 2) {
            float ox = 120 + side * (0.43f + out * 0.6f) * U, oy = 120 + (0.37f + out) * N;
            float a = -side * (0.62f + shake), c = cosf(a), s = sinf(a);
            int x0 = int(ox - 80), x1 = int(ox + 80), yy0 = int(oy - 80), yy1 = int(oy + 80);
            if (x0 < 0) x0 = 0;
            if (yy0 < 0) yy0 = 0;
            if (x1 > N) x1 = N;
            if (yy1 > N) yy1 = N;
            if (yy0 >= yy1) continue;
            int seen0 = N, seen1 = 0;
            for (int y = yy0; y < yy1; ++y)
                for (int x = x0; x < x1; ++x) {
                    float dx = x + 0.5f - ox, dy = y + 0.5f - oy;
                    float u = (dx * c + dy * s) / (2 - squeeze) + w / 2;
                    float v = (-dx * s + dy * c - kick * U) / squeeze + tall * 0.2f;
                    u = u * TUBE_W / w - 0.5f; v = v * TUBE_H / tall - 0.5f;
                    if (u < 0 || v < 0 || u >= TUBE_W - 1 || v >= TUBE_H - 1) continue;
                    if (sample(x, y, u, v)) { if (y < seen0) seen0 = y; seen1 = y + 1; }
                }
            if (seen1) touch(seen0, seen1);
        }
    }
    bool sample(int x, int y, float u, float v) {
        int iu = int(u), iv = int(v);
        float fu = u - iu, fv = v - iv;
        const uint8_t *p = TUBE + (iv * TUBE_W + iu) * 4, *q = p + TUBE_W * 4;
        if (!(p[3] | p[7] | q[3] | q[7])) return false;
        float m[4];
        for (int i = 0; i < 4; ++i)
            m[i] = (p[i] * (1 - fu) + p[i + 4] * fu) * (1 - fv) + (q[i] * (1 - fu) + q[i + 4] * fu) * fv;
        uint16_t &o = fb[y * N + x];
        float keep = 1 - m[3] / 255;
        int r = int(m[0] + (o >> 11) * 8.226f * keep), g = int(m[1] + (o >> 5 & 63) * 4.048f * keep),
            b = int(m[2] + (o & 31) * 8.226f * keep);
        o = uint16_t((r > 255 ? 31 : r >> 3) << 11 | (g > 255 ? 63 : g >> 2) << 5 | (b > 255 ? 31 : b >> 3));
        return true;
    }
    void draw(const Piece &p) {
        if (!p.out) return;
        float cx = 120 + p.x * U * 1.04f, cy = 120 + p.y * N, s = p.size * U, age = p.age;
        float reach = p.kind == CURL ? s * 1.6f + 3 : s + 2;
        if (cx < -reach || cx > N + reach || cy < -reach || cy > N + reach) return;
        float a = p.phase + p.spin * age * (age < 1 ? 1 : 0.55f + 0.45f / age), c = cosf(a), n = sinf(a);
        if (p.kind == CURL) { curl(p, cx, cy, s, c, n); return; }
        float flat = p.kind == STAR ? 1 : 0.18f + 0.82f * fabsf(cosf(p.phase + p.flip * age));
        int x0 = int(cx - reach), x1 = int(cx + reach) + 1, y0 = int(cy - reach), y1 = int(cy + reach) + 1;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 > N) x1 = N;
        if (y1 > N) y1 = N;
        if (x0 >= x1 || y0 >= y1) return;
        touch(y0, y1);
        for (int y = y0; y < y1; ++y)
            for (int x = x0; x < x1; ++x) {
                float dx = x + 0.5f - cx, dy = y + 0.5f - cy;
                float u = dx * c + dy * n, v = -dx * n + dy * c;
                float d = edge(p.kind, u, v, s, flat); // 到边的距离，里面是负的
                if (d >= 1) continue;
                // 外圈 1 像素墨线，里面是纸的颜色
                if (d > -1) put(x, y, INK, clamp(1 - d));
                if (d < 0) put(x, y, p.color, clamp(-d));
            }
    }
    static float edge(Kind kind, float u, float v, float s, float flat) {
        if (kind == RECT) {
            float a = fabsf(u) - s * 0.73f, b = fabsf(v) - s * 0.48f * flat;
            return a > b ? a : b;
        }
        if (kind == DOT) {
            float rx = s * 0.5f, ry = s * 0.46f * flat;
            float k = sqrtf(u * u / (rx * rx) + v * v / (ry * ry));
            float g = sqrtf(u * u / (rx * rx * rx * rx) + v * v / (ry * ry * ry * ry));
            return g < 1e-4f ? -ry : k * (k - 1) / g;
        }
        // 五角星：折到一个角里，只算一条边
        constexpr float PART = 0.628319f; // 36°
        float r = sqrtf(u * u + v * v), a = fabsf(atan2f(u, -v));
        a = fabsf(a - 2 * PART * floorf(a / (2 * PART) + 0.5f));
        float px = r * sinf(a), py = r * cosf(a);
        constexpr float ix = 0.32f * 0.587785f, iy = 0.32f * 0.809017f, ex = ix, ey = iy - 0.74f;
        constexpr float len = 0.516473f; // sqrt(ex² + ey²)
        return (px * -ey + (py - s * 0.74f) * ex) / len;
    }
    void curl(const Piece &p, float cx, float cy, float s, float c, float n) {
        constexpr int PARTS = 14;
        float px[PARTS + 1], py[PARTS + 1];
        for (int k = 0; k <= PARTS; ++k) {
            float f = float(k) / PARTS, u = (f - 0.5f) * s * 3, v = sinf(f * 11 + p.age * 5) * s * 0.36f;
            px[k] = cx + u * c - v * n; py[k] = cy + u * n + v * c;
        }
        for (int pass = 0; pass < 2; ++pass) {
            float w = U * (pass ? 0.0085f : 0.0125f) / 2;
            for (int k = 0; k < PARTS; ++k) line(px[k], py[k], px[k + 1], py[k + 1], w, pass ? p.color : INK);
        }
    }
    void line(float ax, float ay, float bx, float by, float w, uint16_t color) {
        float m = w + 1;
        int x0 = int((ax < bx ? ax : bx) - m), x1 = int((ax > bx ? ax : bx) + m) + 1;
        int y0 = int((ay < by ? ay : by) - m), y1 = int((ay > by ? ay : by) + m) + 1;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 > N) x1 = N;
        if (y1 > N) y1 = N;
        if (x0 >= x1 || y0 >= y1) return;
        touch(y0, y1);
        float ex = bx - ax, ey = by - ay, l = ex * ex + ey * ey;
        for (int y = y0; y < y1; ++y)
            for (int x = x0; x < x1; ++x) {
                float dx = x + 0.5f - ax, dy = y + 0.5f - ay, h = l > 0 ? clamp((dx * ex + dy * ey) / l) : 0;
                dx -= ex * h; dy -= ey * h;
                float d = w + 0.5f - sqrtf(dx * dx + dy * dy);
                if (d > 0) put(x, y, color, clamp(d));
            }
    }
};
#pragma GCC pop_options
