# 小方块版外壳：屏幕板和主板叠在一起的小方块。单位毫米。
# 坐标：屏幕板自己的 STEP 坐标；Z=0 是屏幕板背面，-Z 是屏幕朝外的一面，+Z 是背盖。USB 在 +X。
# 主板翻面放：X = x+SX，Y = CY-y，Z = G-z。两头排线座对齐，针脚正好 1 对 8。
# 依赖：pip install numpy manifold3d trimesh      运行：python nano_case.py
import os, csv, numpy as np, trimesh
from manifold3d import Manifold, CrossSection, JoinType

OUT = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(OUT, "Positions_mm.csv")
G = 7.5                         # 两块板之间的距离，排线收在这里
SX, CY = 30.1, 12.83            # 主板位置
X0, X1, Y0, Y1 = -6.1, 32.0, -5.42, 32.08   # 外形，显示区在正中
ZF, ZS, ZB = -4.5, 10.9, 12.5   # 正面、分缝、背面
CX0, CX1, CY0, CY1 = -4.3, 30.3, -.3, 26.75 # 内腔
AA = (1.23, 24.63, 1.63, 25.03) # 显示区
SCREWS = [(1, -2.9), (25, -2.9)]
CLIP = [(-2.35, 4), (-2.35, 22.6)]

# 主板板框，取自 STEP
MAIN = [(-27.2,-3.4),(-23.5,-3.4),(-22.75,-3.82),(-22.5,-4.47),(-22.5,-11.25),(-22,-11.75),(-3.75,-11.75),(-2.87,-11.46),(-2.25,-10.25),(-2.25,-5.75),(-1.75,-5.25),(-.5,-5.25),(0,-4.75),(0,4.75),(-.5,5.25),(-1.75,5.25),(-2.25,5.75),(-2.25,10.25),(-2.87,11.46),(-3.75,11.75),(-21,11.75),(-22.21,11.13),(-22.5,10.25),(-22.5,4.6),(-22.92,3.65),(-23.58,3.4),(-27.2,3.4),(-28.09,2.88),(-28.28,2.2),(-28.28,-2.33),(-28,-3)]

COMP = {}                       # 元件外接范围
for q in csv.DictReader(open(DATA, encoding="utf-8-sig")):
    b = [float(q[k]) for k in ("最小X", "最大X", "最小Y", "最大Y", "最小Z", "最大Z")]
    if q["位号"] == "USB1": b[4] = .05
    if q["位号"] != "U2": COMP["主板" if q["板型"].startswith("S3") else "屏幕板", q["位号"]] = b

def box(x0, x1, y0, y1, z0, z1): return Manifold.cube((x1-x0, y1-y0, z1-z0)).translate((x0, y0, z0))
def cyl(x, y, z0, z1, r0, r1=None): return Manifold.cylinder(z1-z0, r0, r0 if r1 is None else r1, 48).translate((x, y, z0))
def hull(*a): return Manifold.batch_hull(list(a))
def mb(x0, x1, y0, y1, z0, z1): return box(x0+SX, x1+SX, CY-y1, CY-y0, G-z1, G-z0)   # 主板坐标里的盒子
def outline(grow=0):
    c = CrossSection([[(x+SX, CY-y) for x, y in MAIN[::-1]]])
    return c.offset(grow, JoinType.Round) if grow else c
def slab(z0, z1, inset=0, r=6.5):
    r -= inset; w, h = X1-X0-2*inset-2*r, Y1-Y0-2*inset-2*r
    return CrossSection.square((w, h)).offset(r, JoinType.Round, 2, 96).translate((X0+inset+r, Y0+inset+r)).extrude(z1-z0).translate((0, 0, z0))
def body():                     # 正反两面的边都磨圆
    R, n = 2.4, 8
    p = [(R*(1-np.cos(a)), R*(1-np.sin(a))) for a in np.linspace(0, np.pi/2, n+1)]     # (离底面, 内缩)
    e = .02
    return hull(*[slab(ZF+z, ZF+z+e, max(i, 0)) for z, i in p], *[slab(ZB-z-e, ZB-z, max(i, 0)) for z, i in p])

def front():
    m = body() ^ box(-50, 80, -50, 80, ZF-1, ZS)
    m -= box(-.35, 29.65, CY0, CY1, -3.3, 1) + box(-.35, CX1, 2.0, 21.5, -3.3, 1)      # 屏幕板
    m -= box(CX0, CX1, CY0, CY1, .1, ZS+1)
    a, b, c, d = AA; g = .3
    m -= hull(box(a-g, b+g, c-g, d+g, -3.35, -3.3), box(a-g-.9, b+g+.9, c-g-.9, d+g+.9, ZF-.05, ZF))
    m -= box(a-g, b+g, c-g, d+g, -3.4, -3)
    m -= box(CX1-1, X1+1, CY-4.75, CY+4.75, 4.05, ZS+1)                                # USB，从背后放进来
    m -= box(X0+.7, CX0+1, CY-5, CY+5, 5.2, 7.8)                                       # 灯的位置壁厚 0.7，会透光
    for x in (3, 20): m -= box(x-.2, x+6.2, CY1-.1, CY1+1.4, 8, 9.6)                   # 背盖卡舌的槽
    for x, y in SCREWS: m -= cyl(x, y, 4, ZS+1, .85)
    return m

def frame():                    # 中框：隔开两块板，护住排线
    z = 4.0
    m = box(-.1, 29.4, -.1, 2.0, 0, z) + box(-.1, 29.4, 21.6, 26.5, 0, z)
    m += box(22.9, 30, 1, 22.5, 3.4, z)                                               # 护板：挡住 USB 外壳
    m += Manifold.cylinder(21.5, .55, .55, 32).rotate((-90, 0, 0)).translate((22.7, 1, 3.7))  # 圆边，不割排线
    P = []                      # 四根柱子，卡在主板四个缺角里
    P += [hull(box(1.9, 8.3, -.1, 2.0, 1.3, 8.4), box(1.9, 8.3, -.1, 7.4, 6.2, 8.4))]
    P += [box(1.9, 8.3, 17.9, 26.5, 0, 8.4)]
    P += [hull(box(25, 30, -.1, 2.0, 1.3, 8.4), box(25, 30, -.1, 7.0, 6.2, 8.4))]
    P += [hull(box(24.9, 30, 21.6, 26.5, 0, 8.4), box(24.9, 30, 18.4, 26.5, 4, 8.4))]
    keep = outline(.2).extrude(5).translate((0, 0, G)) 
    inner = outline(.2).extrude(G-z).translate((0, 0, z))                              # 板子正下方先全部让开，再补托脚
    for p in P: m += p - keep - (inner ^ box(-50, 80, -50, 80, z, G))
    for a in [(-23.4, -21.8, 5.2, 9.8), (-23.4, -22.1, -10.6, -5.2), (-23.4, -21.4, -10.6, -8), (-5.1, -1.5, 7.75, 8.9), (-4, -1.5, -10.2, -7.9)]:
        q = mb(*a, 0, 1.6); m += q                                                     # 托脚，避开元件
    for k, (x0, x1, y0, y1, z0, z1) in COMP.items():                                  # 每个元件四周留 0.25
        m -= mb(x0-.25, x1+.25, y0-.25, y1+.25, z0, z1+.25) if k[0] == "主板" else box(x0-.25, x1+.25, y0-.25, y1+.25, -1, z1+.25)
    m -= box(29.5, 31, -1, 30, -1, .3) + box(-1, 31, 25.2, 27, 7.95, 9)
    m = m ^ box(-.1, 30, -.1, 26.5, 0, 8.4)
    q = sorted(m.decompose(), key=lambda a: -a.volume()); assert sum(a.volume() for a in q[1:]) < 8, [a.volume() for a in q]
    return q[0]                                                                        # 去掉被元件切下来的碎块

def back():
    m = body() ^ box(-50, 80, -50, 80, ZS, ZB+1)
    m += box(CX1+.05, X1-.15, CY-4.6, CY+4.6, 7.65, ZS+.5) ^ body()                             # 盖住 USB 上方
    m += box(CX0+.15, CX1-.15, CY0+.15, CY0+1.15, ZS-1, ZS) + box(CX0+.15, CX0+1.15, CY0+.15, CY1-.15, ZS-1, ZS)
    for x in (3, 20): m += box(x, x+6, CY1-1.35, CY1-.15, 8.15, ZS+.3) + box(x, x+6, CY1-1.35, CY1+1.1, 8.15, 9.4)
    for x, y in [(9.2, 2.8), (9.2, 22.9), (26.4, 4), (26.4, 21.7)]: m += cyl(x, y, 8.85, ZS+.3, 1.2)   # 压住主板
    for x, y in CLIP: m += cyl(x, y, 8.1, ZS+.3, 1.85)
    for x, y in SCREWS: m -= cyl(x, y, ZS-2, ZB+1, 1.2) + cyl(x, y, ZB-1.25, ZB+.01, 1.2, 2.1)
    for x, y in CLIP: m -= cyl(x, y, 8.8, ZB+1, .85)
    return m

def clip():                     # 背夹：侧着打，弯的时候不容易断
    pts = [(-4.9, 0), (1, 0), (1, 1.5), (23.5, 1.5), (25.5, .25), (27.2, .25), (28.4, 1.6), (28.4, 2.4), (26.6, 3.3), (-3.7, 3.3), (-4.9, 2.1)]
    m = CrossSection([pts]).extrude(24).rotate((90, 0, 0)).translate((0, CY+12.5, ZB))
    for x, y in CLIP: m -= cyl(x, y, ZB-1, ZB+5, 1.2) + cyl(x, y, ZB+2.05, ZB+3.31, 1.2, 2.1)
    # 刻一张猫脸，0.5 深。头朝 USB 的反方向
    W = lambda pts, w=.45: sum((CrossSection.batch_hull([CrossSection.circle(w, 24).translate(a), CrossSection.circle(w, 24).translate(b)]) for a, b in zip(pts, pts[1:])), CrossSection())
    head = [(-7.5,0),(-7.6,4.5),(-7.2,7.6),(-3.6,5.6),(0,5.1),(3.6,5.6),(7.2,7.6),(7.6,4.5),(7.5,0),(6,-3.6),(3,-5.4),(0,-5.8),(-3,-5.4),(-6,-3.6),(-7.5,0)]
    f = W(head)
    for s in (-1, 1): f += CrossSection.circle(.95, 32).scale((1, 1.25)).translate((s*3, .2)) + W([(0, -1.4), (s*.6, -2.5), (s*1.8, -2.7), (s*2.5, -2.1)], .35)
    f = f.rotate(90).translate((13.5, CY+.5))
    return m - f.extrude(2).translate((0, 0, ZB+2.8))

# ---------- 检查用：真实元件、板子、排线 ----------
def parts():
    r = {"屏幕板": box(-.015, 26.9, 0, 26.24, -1.2, 0) + box(26.8, 29.37, 0, 2.03, -1.2, 0) + box(26.8, 29.37, 21.24, 26.24, -1.2, 0),
         "屏幕": box(-.1, 29.12, .25, 26.41, -3.1, -1.2), "屏幕尾排": box(18.02, 29.95, 2.31, 21.25, -3.23, .14),
         "主板": outline().extrude(1.2).translate((0, 0, G))}
    for (a, n), b in COMP.items(): r[a+" "+n] = (mb if a == "主板" else box)(*b)
    return r
def ribbon(path, w=4.5, t=.3):
    P = [Manifold.cylinder(w, t/2, t/2, 12).rotate((-90, 0, 0)).translate((x, 13.08-w/2, z)) for x, z in path]
    return sum((hull(a, b) for a, b in zip(P, P[1:])), Manifold())
def arc(x, z, r, a0, a1, n=14): return [(x+r*np.cos(a), z+r*np.sin(a)) for a in np.radians(np.linspace(a0, a1, n))]
CABLES = {
 "短排线，绕一圈": [(14.95, 1), (16.5, .75), (18.5, .5)] + arc(28.6, 1.75, 1.25, -90, 90) + [(22.5, 2.95), (20.5, 4), (18, 5.8), (15, 6.4), (13.05, 6.5)],
 "长排线，来回三折": [(14.95, 1), (16.5, .75), (18.5, .5)] + arc(28.6, 1.6, 1.1, -90, 90) + [(21, 2.7), (15, 2.6), (8, 2.6)] + arc(-2, 3.7, 1.1, 270, 90) + [(8, 4.9), (13, 4.45), (17, 3.7)] + arc(20.4, 5.05, 1.35, -90, 90) + [(17, 6.4), (15, 6.4), (13.05, 6.5)]}
def length(p): return sum(np.hypot(c-a, d-b) for (a, b), (c, d) in zip(p, p[1:])) + 5     # 两头各插进座子约 2.5

def save(m, name, rot=(0, 0, 0)):
    n = len([q for q in m.decompose() if q.volume() > .01]); assert m.status().name == "NoError" and n == 1, (name, n)
    q = m.rotate(rot); b = q.bounding_box(); q = q.translate((0, 0, -b[2])); g = q.to_mesh()
    t = trimesh.Trimesh(g.vert_properties[:, :3], g.tri_verts); assert t.is_watertight, name
    t.export(os.path.join(OUT, name+".stl")); print(f"{name}: {b[3]-b[0]:.1f} × {b[4]-b[1]:.1f} × {b[5]-b[2]:.1f}, {m.volume()/1000:.1f} 立方厘米")

if __name__ == "__main__":
    case = {"1-前壳": front(), "2-中框": frame(), "3-背盖": back(), "4-背夹": clip()}
    save(case["1-前壳"], "1-前壳"); save(case["2-中框"], "2-中框"); save(case["3-背盖"], "3-背盖", (180, 0, 0)); save(case["4-背夹"], "4-背夹", (90, 0, 0))
    P = parts(); bad = 0; assert P["主板"].volume() > 600; N = list(case)
    def hit(a, b, t):
        global bad; v = (a ^ b).volume()
        if v > .01: bad += 1; print("碰撞", t, round(v, 2), [round(x, 1) for x in (a ^ b).bounding_box()])
    for i, a in enumerate(N):
        for b in N[i+1:]: hit(case[a], case[b], a+" / "+b)
        for k in P: hit(case[a], P[k], a+" / "+k)
    for k in P:
        for j in P:
            if k.startswith("主板") and j.startswith("屏幕"): hit(P[k], P[j], k+" / "+j)
    for n, x, y in [("左下", 8, 6), ("左上", 8, 20), ("右下", 27, 5), ("右上", 27, 21)]:
        a = (case["2-中框"] ^ P["主板"].translate((0, 0, -.1)) ^ box(x-5, x+5, y-5, y+5, G-.1, G)).volume()/.1
        print("托住主板", n, f"{a:.1f} 平方毫米"); assert a > .5, n
    for c, p in CABLES.items():
        r = ribbon(p); print(c, f"约 {length(p):.0f} 毫米")
        for k, v in {**case, **P}.items():
            if not k.endswith("FPC1"): hit(r, v, c+" / "+k)
    b = (case["1-前壳"] + case["3-背盖"]).bounding_box(); print(f"整机 {b[3]-b[0]:.1f} × {b[4]-b[1]:.1f} × {b[5]-b[2]:.1f}，加背夹厚 {ZB+3.3-ZF:.1f}；碰撞 {bad} 处")
