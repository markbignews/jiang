# 小猫底座。单位毫米；X 左右，Y 前后（猫脸朝 -Y），Z 向上。
# 依赖：pip install numpy scikit-image manifold3d trimesh     运行：python cat_base.py
import os, numpy as np, trimesh
from skimage.measure import marching_cubes
from manifold3d import Manifold, Mesh, CrossSection

# ---------- 量完实物改这里 ----------
PRISM = {"1.33寸": 25.4}                             # 棱镜边长
SCREEN = {"1.33寸": (26.9, 23.40)}                   # 屏幕板宽, 显示区边长
GAP = 0.5                                            # 棱镜总间隙
PX = 12.0                                            # 棱镜中心在 X 的位置
USB = (18, 12, 9)                                    # 线口宽, 高, 中心离桌面
# ------------------------------------
OUT = os.path.dirname(os.path.abspath(__file__))

# 距离场
def rbox(p, c, h, r):
    q = [np.abs(p[i]-c[i])-(h[i]-r) for i in range(3)]
    return np.sqrt(sum(np.maximum(v, 0)**2 for v in q)) + np.minimum(np.maximum(np.maximum(q[0], q[1]), q[2]), 0) - r
def ell(p, c, r):
    a = [(p[i]-c[i])/r[i] for i in range(3)]; b = [(p[i]-c[i])/r[i]**2 for i in range(3)]
    k = np.sqrt(sum(v*v for v in a)); return k*(k-1)/np.maximum(np.sqrt(sum(v*v for v in b)), 1e-6)
def cap(p, a, b, ra, rb):
    a, b = np.array(a, float), np.array(b, float); d = b-a
    t = np.clip(sum((p[i]-a[i])*d[i] for i in range(3))/d.dot(d), 0, 1)
    return np.sqrt(sum((p[i]-a[i]-t*d[i])**2 for i in range(3))) - (ra+(rb-ra)*t)
def smin(a, b, k):
    h = np.clip(.5+.5*(b-a)/k, 0, 1); return b+(a-b)*h-k*h*(1-h)
def cat(step=.5):
    ax = [np.arange(-68.137, 62, step), np.arange(-48.119, 38, step), np.arange(-4.171, 56, step)]  # 避开整数面
    p = [g.astype(np.float32) for g in np.meshgrid(*ax, indexing="ij")]; X, Y, Z = p
    HX, HZ = -38, 21
    body = rbox(p, (8, 0, 11), (44, 31, 23), 16)
    pad = rbox(p, (PX, 0, 26), (23.5, 25, 10), 1.2)
    head = ell(p, (HX, -19, HZ), (24, 19.5, 20))
    for s in (-1, 1):
        ear = cap((X, (Y+17)*1.5-17, Z), (HX+s*11.5, -17, 31), (HX+s*16.5, -17, 44.5), 10.5, 2.2)/1.5
        head = smin(head, ear, 2)
    d = np.minimum(smin(body, head, 1.5), pad)
    paws = np.minimum(ell(p, (HX-10, -37, 4), (8, 9, 6.5)), ell(p, (HX+10, -37, 4), (8, 9, 6.5)))
    tail = np.minimum(cap(p, (45, -17, 7), (34, -33, 6), 6.5, 6.5), cap(p, (34, -33, 6), (4, -35, 5.5), 6.5, 6))
    d = np.minimum(np.minimum(d, paws), tail)
    d = np.maximum(d, -Z)                             # 底面切平
    out, core = solid(d, ax, step), solid(d+.9, ax, step)
    # 脸和脚趾：刻 0.9 毫米深的槽，之后涂深棕色
    at = lambda x, z, w, h=1: CrossSection.circle(w, 32).scale((1, h)).translate((x, z))
    def pen(pts, w=.55): return sum((CrossSection.batch_hull([at(*a, w), at(*b, w)]) for a, b in zip(pts, pts[1:])), CrossSection())
    art = at(0, -4, 1.7, .75)
    for s in (-1, 1):
        art += at(s*9, 1, 2.2, 1.25) + pen([(0, -4), (s*.5, -6.2), (s*1.6, -7.5), (s*3.4, -7.8), (s*5.2, -6.9)])
        art += pen([(s*14.5, -2.2), (s*20, -1)]) + pen([(s*14.5, -5), (s*19.5, -5.8)])
    face = art.translate((HX, HZ)).extrude(60).rotate((90, 0, 0)).translate((0, -19, 0))
    toe = sum((pen([(s*10+t, 1.5), (s*10+t, 6)]) for s in (-1, 1) for t in (-2.6, 2.6)), CrossSection())
    toes = toe.translate((HX, 0)).extrude(60).rotate((90, 0, 0)).translate((0, -39.5, 0))
    return out - ((face + toes) - core)

def solid(d, ax, step):
    d = np.where(np.abs(d) < 1e-3, 1e-3, d)
    v, f, _, _ = marching_cubes(d, 0, spacing=(step,)*3); v += [a[0] for a in ax]
    m = Manifold(Mesh(v.astype(np.float32), f.astype(np.uint32)))
    if m.volume() < 0: m = Manifold(Mesh(v.astype(np.float32), f[:, ::-1].astype(np.uint32)))
    return max(m.decompose(), key=lambda q: q.volume()).simplify(.02)

def box(x0, x1, y0, y1, z0, z1): return Manifold.cube((x1-x0, y1-y0, z1-z0)).translate((x0, y0, z0))
def cyl(x, y, z0, z1, r0, r1=None): return Manifold.cylinder(z1-z0, r0, r0 if r1 is None else r1, 48).translate((x, y, z0))
def rr(x0, x1, y0, y1, r, z0, z1):
    return CrossSection.square((x1-x0-2*r, y1-y0-2*r)).offset(r, quality=64).translate((x0+r, y0+r)).extrude(z1-z0).translate((0, 0, z0))
def hull(a, b): return Manifold.batch_hull([a, b])
def rect(w, l, z): return box(PX-w/2, PX+w/2, -l/2, l/2, z, z+.01)

SCREWS = [(28.25, 24.6), (28.25, -24.6), (-25.5, 14), (-25.5, -14)]
LID = (-30, 48.5, -27.5, 27.5)
CAV = (-20, 45, -22, 22)
TOP = 36

def shell():
    m = cat()
    x0, x1, y0, y1 = CAV
    m -= rr(x0, x1, y0, y1, 1.5, -1, 20)
    m -= hull(box(x0, x1, y0, y1, 19.99, 20), rect(38.4, 40.4, 28.5))   # 斜顶，不用支撑
    m -= box(PX-19.2, PX+19.2, -20.2, 20.2, 28, TOP+1)
    m -= box(PX-21.2, PX+21.2, -22.2, 22.2, TOP-2, TOP+1)
    m -= rr(*LID, 12, -1, 3.1)
    w, h, z = USB; m -= rr(-h/2, h/2, -w/2, w/2, 3, 0, 20).rotate((0, 90, 0)).translate((44, 0, z))
    for i in range(6): m -= box(-9+i*8, -6.5+i*8, 20, 40, 8, 17)        # 背后通风
    for x, y in SCREWS: m -= cyl(x, y, 3, 11, .85)
    return m

def lid():
    a = LID; m = rr(a[0]+.25, a[1]-.25, a[2]+.25, a[3]-.25, 11.75, 0, 3)
    for y in (-9, 9): m += box(-16, 41, y-1, y+1, 3, 5)                 # 两条垫高板子的筋
    for i in range(7):
        x = -14+i*9
        for y in (-17, 0, 17): m -= box(x-1.5, x+1.5, y-4, y+4, -1, 4)  # 扎带孔，也通风
    for x, y in SCREWS: m -= cyl(x, y, -1, 4, 1.2) + cyl(x, y, -.01, 1.3, 2.1, 1.2)
    return m

def seat(k):
    P, (W, A) = PRISM[k]+GAP, SCREEN[k]
    m = box(-20.95, 20.95, -21.95, 21.95, TOP-2, TOP) + box(-18.95, 18.95, -19.95, 19.95, 28.5, TOP-1)
    m -= box(-P/2, P/2, -P/2, P/2, TOP-3, TOP+1)                        # 棱镜
    m -= box(-A/2-.4, A/2+.4, -A/2-.4, A/2+.4, TOP-5, TOP)              # 显示窗
    w = W/2+.4; m -= box(-w, w, -A/2-2.4, 18.4, 20, TOP-4)              # 屏幕从下面放，排线朝后
    return m.translate((PX, 0, 0))

def save(m, name, flip=False):
    assert m.status().name == "NoError" and len(m.decompose()) == 1, name
    q = m.rotate((180, 0, 0)) if flip else m; b = q.bounding_box(); q = q.translate((0, 0, -b[2])); g = q.to_mesh()
    t = trimesh.Trimesh(g.vert_properties[:, :3], g.tri_verts); assert t.is_watertight, name
    t.export(os.path.join(OUT, name+".stl")); b = q.bounding_box()
    print(f"{name}: {b[3]-b[0]:.1f} × {b[4]-b[1]:.1f} × {b[5]-b[2]:.1f} 毫米, {m.volume()/1000:.1f} 立方厘米, {len(g.tri_verts)} 面")

if __name__ == "__main__":
    s, l = shell(), lid(); seats = {k: seat(k) for k in PRISM}
    save(s, "1-小猫外壳"); save(l, "2-底盖")
    for k in seats: save(seats[k], "3-屏幕座-"+k, flip=True)
    for n, a in [("底盖", l), *seats.items()]:
        v = (s ^ a).volume(); print("和外壳重叠", n, round(v, 3)); assert v < .01
    for n, (w, d, h) in {"方板 42×42×14": (42, 42, 14), "长板 62×28×14": (62, 28, 14)}.items():
        b = box(44.5-w, 44.5, -d/2, d/2, 5, 5+h); print("放得下", n, (b ^ s).volume() + (b ^ l).volume() < .01)
