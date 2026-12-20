#pragma once
// 全息版：把奖章外面的底抠成纯黑。屏幕上黑的地方，镜子里就是透明的。不依赖 Arduino。
// 从四边往里找和角上颜色相近的点，碰到奖章的边就停，奖章里面的深色不动。
#include <initializer_list>
#include <stdint.h>
#include <stdlib.h>

inline bool nearColor(uint16_t a, uint16_t b) {
    // 压缩会让底色有一点深浅，放宽到约 24（满分 255）
    return abs((a >> 11) - (b >> 11)) <= 3 && abs(((a >> 5) & 63) - ((b >> 5) & 63)) <= 6 &&
           abs((a & 31) - (b & 31)) <= 3;
}
// px：240×240 的 RGB565。queue：同样大小的临时内存，每个点最多进一次。
inline bool clearBackdrop(uint16_t *px, uint16_t *queue) {
    constexpr int N = 240;
    const uint16_t base = px[0];
    // 四个角颜色不一样，说明不是纯色底，别动
    for (int i : {N - 1, N * (N - 1), N * N - 1}) if (!nearColor(px[i], base)) return false;
    int head = 0, tail = 0;
    // 进过队的点先记成 DONE，最后再统一涂黑；奖章里万一有同样的颜色，也不会被当成底
    constexpr uint16_t DONE = 0xF81F;
    auto add = [&](int i) {
        if (px[i] != DONE && nearColor(px[i], base)) { px[i] = DONE; queue[tail++] = uint16_t(i); }
    };
    for (int k = 0; k < N; ++k) { add(k); add(N * (N - 1) + k); add(k * N); add(k * N + N - 1); }
    while (head < tail) {
        int i = queue[head++], x = i % N, y = i / N;
        if (x) add(i - 1);
        if (x < N - 1) add(i + 1);
        if (y) add(i - N);
        if (y < N - 1) add(i + N);
    }
    for (int k = 0; k < tail; ++k) px[queue[k]] = 0;
    // 亮底和黑边之间有一圈过渡的灰点，留着会像毛边。紧挨着底的两圈去掉，外面那圈是黑描边，本来就看不见
    if ((base >> 11) > 15) {
        for (int ring = 0, from = 0, to = tail; ring < 2; ++ring) {
            int end = to;
            for (int k = from; k < to; ++k) {
                int i = queue[k], x = i % N, y = i / N;
                for (int d = 0; d < 4; ++d) {
                    if ((d == 0 && !x) || (d == 1 && x == N - 1) || (d == 2 && !y) || (d == 3 && y == N - 1)) continue;
                    int n = i + (d == 0 ? -1 : d == 1 ? 1 : d == 2 ? -N : N);
                    if (px[n]) { px[n] = 0; queue[end++] = uint16_t(n); }
                }
            }
            from = to; to = end;
        }
    }
    return true;
}
