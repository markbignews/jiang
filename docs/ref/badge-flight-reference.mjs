// 只按 docs/DRAWING.md 写的奖章与飞行参考实现，并和标准数据核对。
// 运行：node docs/ref/badge-flight-reference.mjs
import fs from 'node:fs';
import { pen } from './pen-reference.mjs';
const J = n => JSON.parse(fs.readFileSync(new URL(`./data/${n}.json`, import.meta.url)));
const B = J('badge'), icons = J('icons'), V = J('vectors'), S = J('badgeScenes'), F = J('flights'), art = J('art');
let bad = 0; const check = (name, ok, more = '') => { if (!ok) bad++; console.log(ok ? '合格  ' : '不合格', name, more); };

// ---- 路径取点 ----
export function measure(cmds) {
  const P = []; let x = 0, y = 0, sx = 0, sy = 0;
  const add = (a, b) => { const l = P.at(-1); P.push([a, b, l ? l[2] + Math.hypot(a - l[0], b - l[1]) : 0]); };
  for (const [c, ...v] of cmds) {
    if (c === 'M') { [x, y] = [sx, sy] = v; add(x, y); } else if (c === 'L') { [x, y] = v; add(x, y); } else if (c === 'Z') { add(sx, sy); x = sx; y = sy; }
    else { const p = [[x, y]]; for (let i = 0; i < v.length; i += 2) p.push([v[i], v[i + 1]]);
      for (let i = 1; i <= 128; i++) { let q = p; const t = i / 128; while (q.length > 1) q = q.slice(1).map((b, k) => [q[k][0] + (b[0] - q[k][0]) * t, q[k][1] + (b[1] - q[k][1]) * t]); add(...q[0]); }
      [x, y] = v.slice(-2); }
  }
  const at = d => { let a = 0, b = P.length - 1; d = Math.max(0, Math.min(P[b][2], d)); while (b - a > 1) { const m = (a + b) >> 1; if (P[m][2] <= d) a = m; else b = m; } const l = P[b][2] - P[a][2], t = l ? (d - P[a][2]) / l : 0; return [P[a][0] + (P[b][0] - P[a][0]) * t, P[a][1] + (P[b][1] - P[a][1]) * t]; };
  return { length: P.at(-1)[2], at };
}
// ---- 调色 ----
export const tint = (c, k) => '#' + [1, 3, 5].map((i, n) => { const v = parseInt(c.slice(i, i + 2), 16), t = k > 0 ? [255, 250, 238] : [74, 50, 32]; return Math.round(v + (t[n] - v) * Math.abs(k)).toString(16).padStart(2, '0'); }).join('');
check('调色', V.tint.every(([c, k, o]) => tint(c, k) === o));
// ---- 由名字算外观 ----
export function specFor(name, salt, tag, icon) {
  let h = salt * 37 + 7; for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) % 99991;
  const hits = icons.filter(i => i.keywords.some(k => name.includes(k))), fb = B.keywordFallback.find(f => new RegExp(f.pattern, f.ignoreCase ? 'i' : '').test(name));
  return { shape: B.shapes[h % 9], fill: B.fills[B.fillByTag[tag]], band: B.bands[(h >> 4) % 6], deco: B.decos[(h >> 3) % 4], icon: icon || (hits.length ? hits[salt % hits.length].id : fb ? fb.icon : B.defaultIconByTag[tag]) };
}
for (const v of V.spec) check(`外观 ${v.name} ${v.salt}`, JSON.stringify(specFor(v.name, v.salt, v.tag, v.icon)) === JSON.stringify(v.out));
// ---- 切面 ----
export function cuts(shape) {
  const m = measure(B.outlines[shape]), p = Array.from({ length: 96 }, (_, i) => m.at(i / 96 * m.length)), z = (q, s) => [60 + (q[0] - 60) * s, 98 + (q[1] - 98) * s], rim = [[], [], [], [], []], rays = [];
  for (let i = 0; i < 96; i++) { const a = p[i], b = p[(i + 1) % 96], dx = b[0] - a[0], dy = b[1] - a[1], l = Math.hypot(dx, dy) || 1; let nx = dy / l, ny = -dx / l; if (nx * (a[0] - 60) + ny * (a[1] - 98) < 0) { nx = -nx; ny = -ny; } rim[Math.min(4, Math.floor((nx * -.5 + ny * -.866 + 1) / 2 * 5))].push([z(a, 1), z(b, 1), z(b, .78), z(a, .78)]); }
  for (let i = 0; i < 96; i += 8) rays.push([[60, 98], ...Array.from({ length: 5 }, (_, j) => z(p[(i + j) % 96], .76))]);
  return { rim, rays };
}
for (const k in V.cuts) { const c = cuts(k), v = V.cuts[k], d = c.rim.map((r, i) => Math.abs(r.length - v.rimQuadsPerTone[i])); check(`切面 ${k}`, Math.max(...d) <= 1, c.rim.map(r => r.length).join() + ' 对 ' + v.rimQuadsPerTone.join()); }
// ---- 奖章图层：每层 [填充色, 变换] ----
export function layers(sp, w = 1) {
  const C = sp.fill, flat = ['hex', 'shield', 'star', 'flower'].includes(sp.shape), cy = sp.shape === 'shield' ? 94 : 98, at = k => [k, 0, 0, k, 60 - 60 * k, 98 - 98 * k], o = [], L = (fill, t, extra) => o.push({ fill, t, ...extra });
  L(undefined, [1, 0, 0, 1, 0, 7]); L(undefined); L(tint(C, -.55), [1, 0, 0, 1, 0, 7]); L('@ink', [1, 0, 0, 1, 0, 7]); L(tint(C, .12));
  cuts(sp.shape).rim.forEach((r, i) => r.length && L(tint(C, [-.42, -.18, .12, .46, .78][i])));
  L('@ink'); L(tint(C, -.5), at(.79)); L(tint(C, -.12), at(.745)); L(tint(C, .14)); L('@ink', at(.78));
  if (!flat && sp.deco === 'dots') for (let i = 0; i < 16; i++) L('@ink'); else if (!flat && sp.deco === 'ticks') L('@ink'); else if (sp.deco === 'double') L('@ink', at(.89), { opacity: .5 });
  L('group', [1.08, 0, 0, 1.08, 60 - 24 * 1.08, cy - 24 * 1.08], { kids: [tint(C, -.62), '#1e1b18', '#fff4dc'] }); L('#fffdf7', undefined, { opacity: .9, hidden: flat });
  return o;
}
for (const n in S) if (n !== 'ribbonForCat') {
  const p = B.presets.find(x => x.name === n), mine = layers(p), theirs = S[n].children, near = (a, b) => !a && !b || a && b && a.every((v, i) => Math.abs(v - b[i]) < .02);
  check(`奖章 ${n}`, mine.length === theirs.length && mine.every((m, i) => { const t = theirs[i]; return near(m.t, t.transform) && (m.kids ? t.children.map(c => c.fill).join() === m.kids.join() : m.fill === t.fill) && (m.opacity ?? 1) === (t.opacity ?? 1) && !!m.hidden === !!t.hidden; }), `${mine.length} 层`);
}
// ---- 飞行 ----
const EASE = { out: t => .35 * t + .65 * t * t * (3 - 2 * t), glide: t => t + .05 * Math.sin(2 * Math.PI * t), swoop: t => t - .05 * Math.sin(2 * Math.PI * t) }, clamp = (v, m) => Math.max(-m, Math.min(m, v));
export function flight({ path, ms, w, ease, badge, hold, to }) {
  const m = measure(path), N = Math.round(ms / 16.7), dt = ms / N / 1e3, plane = [], hook = []; let last = null;
  for (let i = 0; i <= N; i++) { const l = m.length * ease(i / N), a = m.at(l), b = m.at(l + 2), c = m.at(l - 2); let g = Math.atan2(b[1] - c[1], b[0] - c[0]) * 180 / Math.PI + 26; if (last !== null) { while (g - last > 180) g -= 360; while (g - last < -180) g += 360; } last = g; const q = g * Math.PI / 180, bx = -.02 * w, by = .19 * w; plane.push([...a, g]); hook.push([a[0] + bx * Math.cos(q) - by * Math.sin(q), a[1] + bx * Math.sin(q) + by * Math.cos(q)]); }
  if (!badge) return { plane };
  const near = hold ? hook.reduce((k, p, i) => Math.hypot(p[0] - hold[0], p[1] - hold[1]) < Math.hypot(hook[k][0] - hold[0], hook[k][1] - hold[1]) ? i : k, 0) : 0, end = to ? Math.max(2, hook.findIndex(p => p[0] >= to[0] - 34)) : N, out = [];
  let f = 0, v = hold ? clamp(-(hook[near + 1][0] - hook[near][0]) / dt / 70, 8) : 0;
  for (let i = 0; i <= end; i++) { let p = hook[i]; if (i < near) p = hold; else { const a = i && i < N ? (hook[i + 1][0] - 2 * hook[i][0] + hook[i - 1][0]) / dt / dt : 0; for (let k = 0; k < 4; k++) { v += (-55 * Math.sin(f) - clamp(a / 70, 60) * Math.cos(f) - 2.2 * v) * dt / 4; f = clamp(f + v * dt / 4, .95); } const z = hold ? Math.max(0, 1 - (i - near) / 9) : 0; p = [p[0] + (hold ? (hold[0] - hook[near][0]) * z : 0), p[1] + (hold ? (hold[1] - hook[near][1]) * z : 0)]; } out.push([...p, -f * 57.3]); }
  return { plane, badge: out };
}
const W = 390, runs = {
  takeoff: (([x, y]) => ({ path: [['M', x, y], ['C', x + 40, y + 64, W * .86, y + 56, W * .86, y - 36], ['C', W * .86, y - 150, W * .4, y - 135, W * .45, y - 40], ['C', W * .52, y + 52, W * .8, y - 50, W + 110, y - 250]], ms: 2100, w: 92, ease: EASE.out }))([195, 250]),
  deliver: (([x, y]) => ({ path: [['M', -90, y - 130], ['C', W * .1, y - 100, x - 110, y, x, y], ['C', x + 110, y, W * .85, y - 70, W + 110, y - 170]], ms: 2600, w: 104, ease: EASE.glide, badge: true, to: [x, 430] }))([195, 300]),
  pickup: (([x, y]) => ({ path: [['M', -90, y - 130], ['C', W * .05, y - 110, x - 110, y - 22, x, y - 22], ['C', x + 110, y - 22, W * .82, y - 100, W + 130, y - 300]], ms: 2400, w: 116, ease: EASE.swoop, badge: true, hold: [x, y] }))([195, 260]),
};
for (const k in runs) { const r = flight(runs[k]); for (const q of ['plane', 'badge']) { const a = r[q], b = F[k][q]?.frames; if (!a && !b) continue; let d = 0, g = 0; const same = a.length === b.length; if (same) a.forEach((p, i) => { d = Math.max(d, Math.hypot(p[0] - b[i][0], p[1] - b[i][1])); g = Math.max(g, Math.abs(p[2] - b[i][2])); }); check(`飞行 ${k} ${q}`, same && d <= 1.5 && g <= 2, `${a.length} 帧，位置差 ${d.toFixed(2)}，角度差 ${g.toFixed(2)}`); } }
console.log(bad ? `不合格 ${bad} 处` : '全部合格'); process.exit(bad ? 1 : 0);
