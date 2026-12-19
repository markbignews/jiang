// 全息版的画稿。坐标取自 hardware/stand/model2.step（毫米），方镜 25.4，按卡槽后仰 30°，投影后用手绘的笔描线。
// node docs/ref/device-art.mjs 写出 data/cube.json，再复制到 ios/Jiang/。小方块版 slab.json 是原来的画稿，不由这里生成。
import fs from 'node:fs';
import { pen } from './pen-reference.mjs';
const r1 = v => Math.round(v * 10) / 10;
// 从正面略偏右、略高处看。x 负方向朝前，y 负方向在右手边
const yaw = .2, pitch = .13, K = 3.22, CX = 97, CY = 157;
const at = (x, y, z) => { x += 12.4; const c = Math.cos(yaw), s = Math.sin(yaw), side = -y * c + x * s * 1, deep = x * c + y * s; return [CX + K * side, CY - K * (z * Math.cos(pitch) + deep * Math.sin(pitch))]; };
const path = (pts, r = 0, close = true) => { // r：圆角半径，毫米的投影
  const q = pts.map(p => at(...p)), n = q.length, out = [];
  q.forEach((p, i) => {
    const a = q[(i + n - 1) % n], b = q[(i + 1) % n], t = (o) => { const d = Math.hypot(o[0] - p[0], o[1] - p[1]), k = Math.min(r, d / 2) / d; return [p[0] + (o[0] - p[0]) * k, p[1] + (o[1] - p[1]) * k]; };
    if (!r || (!close && (i === 0 || i === n - 1))) out.push([out.length ? 'L' : 'M', ...p]);
    else { out.push([out.length ? 'L' : 'M', ...t(a)]); out.push(['Q', ...p, ...t(b)]); }
  });
  if (close) out.push(['Z']); return out;
};
const fill = (d, f, opacity = 1, more = {}) => ({ fill: f, opacity, path: d.map(c => c.map(v => typeof v === 'number' ? r1(v) : v)), ...more });
const line = (d, s, w = 2, opacity = 1) => fill(pen(d, { w, s, j: .6, br: 0 }).flatMap(g => [...g.map((p, i) => [i ? 'L' : 'M', ...p]), ['Z']]), '@k', opacity);

// 方镜：卡槽平面法线 (0.5, 0, 0.87)
const L = 25.4, c30 = Math.cos(Math.PI / 6), up = [.5, 0, c30], back = [c30, 0, -.5], o = [-25.6, 0, 22.9];
const v = (b, y, u) => [o[0] + back[0] * b * L + up[0] * u * L, y * L / 2, o[2] + back[2] * b * L + up[2] * u * L]; // b 0 前 1 后，y 1 左 -1 右，u 0 下 1 上
const front = [v(0, 1, 0), v(0, 1, 1), v(0, -1, 1), v(0, -1, 0)], right = [v(0, -1, 0), v(0, -1, 1), v(1, -1, 1), v(1, -1, 0)];
// 支架
const wallFront = m => [[-33.6, m * 12.1, 0], [-25.8, m * 10, 22], [-26.5, m * 13.6, 21], [-32, m * 20, 0]];
const wallSide = m => [[-32, m * 20, -1.5], [-26.5, m * 13.6, 21], [-23.4, m * 13.6, 25], [-2, m * 13.6, 25], [2.5, m * 16, 14], [8.6, m * 21, 0], [8.6, m * 21, -1.5]];
const inner = [[-33.6, 12.1, 0], [-25.8, 10, 22], [-23.4, 12.8, 25], [-2, 12.8, 25], [2, 10, 20], [7, 12.1, 0]];
const floor = [[-33.6, 12.1, 0], [7, 12.1, 0], [7, -12.1, 0], [-33.6, -12.1, 0]];
const step = [[-1.7, 12.1, 0], [-1.7, 11.6, 5], [-1.7, -11.6, 5], [-1.7, -12.1, 0]];
const R = 21.5, F = -33.9, B = 9.1;
const baseFront = [[F, R - 1, 0], [F, -R + 5, 0], [F, -R + 5, -10], [F, R - 1, -10]];
const baseSide = [[F, -R + 5, 0], [F + 5, -R, 0], [B, -R, 0], [B, -R, -10], [F + 5, -R, -10], [F, -R + 5, -10]];
const baseAll = [[F, R - 1, 0], [F, -R + 5, 0], [F + 5, -R, 0], [B, -R, 0], [B, -R, -10], [F + 5, -R, -10], [F, -R + 5, -10], [F, R - 1, -10]];

const q = front.map(p => at(...p)), mx = q.reduce((a, p) => a + p[0], 0) / 4, my = q.reduce((a, p) => a + p[1], 0) / 4, w = 64, h = w * 108 / 104;
const beam = [v(0, .6, .02), v(0, .86, .94), v(0, -.86, .94), v(0, -.6, .02)];
const holo = {
  viewBox: [0, 0, 206, 204], badge: { box: [mx - w / 2, my - h / 2, w, h].map(r1), viewBox: [8, 46, 104, 108], dim: .3 },
  back: [
    fill(path(inner), '@b', .42), line(path(inner), 21, 1.5, .8),
    fill(path(floor), '@b', .3), fill(path(step), '@hd'), line(path(step), 23, 1.4, .7),
    fill(path(right), '@hd', .45), fill(path(front), '@f', .6),
    line(path([v(1, 1, 0), v(1, 1, 1)], 0, false), 15, 1.2, .3), line(path([v(0, 1, 0), v(1, 1, 0), v(1, -1, 0)], 0, false), 16, 1.2, .3), line(path([v(0, 1, 1), v(1, 1, 1), v(1, -1, 1)], 0, false), 17, 1.3, .4),
  ],
  beam: fill(path(beam), '#ffd98a', .32, { dim: .07 }),
  front: [
    line(path(right), 8, 1.9), line(path(front), 2, 2.1),
    line(path([v(0, .84, .8), v(0, .84, .9), v(0, .72, .93)], 3, false), 11, 2, .4),
    fill(path(wallSide(-1), 3), '@hd'), fill(path(wallSide(-1), 3), '@b', .28), line(path(wallSide(-1), 3), 6, 2.1),
    ...[1, -1].flatMap((m, i) => [fill(path(wallFront(m), 2), '@hd'), line(path(wallFront(m), 2), 30 + i, 2.1)]),
    fill(path(baseAll, 4), '@hd'), fill(path(baseSide, 4), '@b', .28), line(path(baseAll, 4), 14, 2.2),
  ],
};
fs.writeFileSync(new URL('./data/cube.json', import.meta.url), JSON.stringify(holo));
