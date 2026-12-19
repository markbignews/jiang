// 不依赖浏览器的画笔参考实现。Swift 版照这个移植。
// 自检：node docs/ref/pen-reference.mjs
import fs from 'node:fs';
export const rnd = s => { const x = Math.sin(s * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
export function noise(t, s) {
  const i = Math.floor(t), f = t - i, u = f * f * (3 - 2 * f);
  return (rnd(i + s * 57) * (1 - u) + rnd(i + 1 + s * 57) * u) * 2 - 1;
}
// 把一条子路径拉成折线，并记下每个点的累计长度。闭合段 Z 也算长度。
function flatten(cmds) {
  const P = []; let x = 0, y = 0, sx = 0, sy = 0;
  const add = (a, b) => { const l = P.at(-1); P.push([a, b, l ? l[2] + Math.hypot(a - l[0], b - l[1]) : 0]); };
  for (const [c, ...v] of cmds) {
    if (c === 'M') { [x, y] = [sx, sy] = v; add(x, y); }
    else if (c === 'L') { [x, y] = v; add(x, y); }
    else if (c === 'Z') { add(sx, sy); [x, y] = [sx, sy]; }
    else {
      const q = c === 'Q', [x0, y0] = [x, y], n = 64;
      for (let i = 1; i <= n; i++) {
        const t = i / n, m = 1 - t;
        if (q) add(m * m * x0 + 2 * m * t * v[0] + t * t * v[2], m * m * y0 + 2 * m * t * v[1] + t * t * v[3]);
        else add(m ** 3 * x0 + 3 * m * m * t * v[0] + 3 * m * t * t * v[2] + t ** 3 * v[4], m ** 3 * y0 + 3 * m * m * t * v[1] + 3 * m * t * t * v[3] + t ** 3 * v[5]);
      }
      [x, y] = v.slice(-2);
    }
  }
  return P;
}
function pointAt(P, d) {
  let a = 0, b = P.length - 1;
  while (b - a > 1) { const m = (a + b) >> 1; if (P[m][2] <= d) a = m; else b = m; }
  const l = P[b][2] - P[a][2], t = l ? Math.max(0, Math.min(1, (d - P[a][2]) / l)) : 0;
  return [P[a][0] + (P[b][0] - P[a][0]) * t, P[a][1] + (P[b][1] - P[a][1]) * t];
}
// 返回若干个闭合多边形，直接填充，不要描边
export function pen(cmds, { w = 1.7, s = 1, gap = 0, j = .8, k = 1, br = 1 } = {}) {
  const subs = []; for (const c of cmds) { if (c[0] === 'M') subs.push([]); subs.at(-1).push(c); }
  const out = [];
  subs.forEach((sub, n) => {
    const P = flatten(sub), full = P.at(-1)[2]; if (!full) return;
    const L = full * (1 - gap), step = Math.max(2 * k, Math.min(5 * k, L / 6));
    const N = Math.max(2, Math.ceil(L / step - 1e-6)), q = s * 13 + n * 7;
    const cut = br && L > 90 * k && rnd(q) > .55 ? .2 + rnd(q + 1) * .6 : -1;
    let a = [], b = []; const flush = () => { if (a.length > 1) out.push(a.concat(b.reverse())); a = []; b = []; };
    for (let i = 0; i <= N; i++) {
      const at = i / N * L, p = pointAt(P, at), e = pointAt(P, Math.min(full, at + .6)), o = pointAt(P, Math.max(0, at - .6));
      const dx = e[0] - o[0], dy = e[1] - o[1], m = Math.hypot(dx, dy) || 1, nx = -dy / m, ny = dx / m;
      const off = noise(at / (15 * k), q) * j * k;
      const h = w * k / 2 * (.72 + .38 * noise(at / (26 * k), q + 3)) * (i === 0 || i === N ? .45 : 1);
      if (cut > 0 && Math.abs(at - cut * L) < 2.6 * k) { flush(); continue; }
      a.push([p[0] + nx * (off + h), p[1] + ny * (off + h)]); b.push([p[0] + nx * (off - h), p[1] + ny * (off - h)]);
    }
    flush();
  });
  return out;
}
if (process.argv[1] && import.meta.url.endsWith('pen-reference.mjs') && process.argv[1].endsWith('pen-reference.mjs')) {
  const V = JSON.parse(fs.readFileSync(new URL('./data/vectors.json', import.meta.url)));
  let bad = 0;
  for (const [x, y] of V.rnd) if (Math.abs(rnd(x) - y) > 1e-6) bad++;
  for (const [t, s, y] of V.noise) if (Math.abs(noise(t, s) - y) > 1e-6) bad++;
  V.pen.forEach((v, i) => {
    const r = pen(v.path, v.opt); let worst = 0;
    const same = r.length === v.polygons.length && r.every((p, a) => p.length === v.polygons[a].length);
    if (same) r.forEach((p, a) => p.forEach((z, b) => { worst = Math.max(worst, Math.hypot(z[0] - v.polygons[a][b][0], z[1] - v.polygons[a][b][1])); }));
    if (!same || worst > .2) bad++;
    console.log(`pen ${i}: 多边形 ${r.length}，点数一致 ${same}，最大偏差 ${worst.toFixed(3)}`);
  });
  console.log(bad ? `不合格 ${bad} 处` : '全部合格'); process.exit(bad ? 1 : 0);
}
