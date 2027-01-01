"""畫分頁列的圖示（ios/BanGo/Assets.xcassets/bango.*.symbolset）。

線條粗細、圓角和版位照 JuanGo、WenGo 的 symbol set：100×100 的格子，線寬 6.6。
需要 shapely：python3 -m venv /tmp/v && /tmp/v/bin/pip install shapely
用法：/tmp/v/bin/python tools/make_tab_symbols.py 模板.svg   （模板用 wengo.bank.svg 這類只有 Regular-M 的檔）
"""
import json, math, pathlib, re, sys
from shapely.geometry import LineString, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union

W = 6.6
OUT = pathlib.Path(__file__).resolve().parent.parent / "ios/BanGo/Assets.xcassets"

def line(*p): return LineString(p).buffer(W / 2, quad_segs=12)
def ring(shape): return shape.exterior.buffer(W / 2, quad_segs=12)
def rounded(x0, y0, x1, y1, r): return box(x0 + r, y0 + r, x1 - r, y1 - r).buffer(r, quad_segs=16)
def arc(cx, cy, r, a, b, n=24):
    return line(*[(cx + r * math.cos(math.radians(a + (b - a) * i / n)), cy + r * math.sin(math.radians(a + (b - a) * i / n))) for i in range(n + 1)])
def star(cx, cy, r, waist=.30, n=14):
    """四角星光：每一邊是往中心凹的曲線"""
    pts, tips = [], [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]
    for i in range(4):
        (x0, y0), (x1, y1) = tips[i], tips[(i + 1) % 4]
        qx, qy = cx + (x0 + x1 - 2 * cx) * waist / 2, cy + (y0 + y1 - 2 * cy) * waist / 2
        for k in range(n):
            t = k / n
            pts.append(((1 - t) ** 2 * x0 + 2 * t * (1 - t) * qx + t * t * x1, (1 - t) ** 2 * y0 + 2 * t * (1 - t) * qy + t * t * y1))
    return Polygon(pts).buffer(1.6, quad_segs=8)

frame = ring(rounded(12, 12, 88, 88, 17))  # 中間那顆：跟「＋」「鉛筆」一樣的圓角方框
horn = Polygon([(17, 40), (33, 40), (66, 21), (66, 75), (33, 58), (17, 58)]).buffer(-3).buffer(6, quad_segs=12).buffer(-3)
SYMBOLS = {
    "bango.notice": [ring(horn), line((29, 61), (34, 82), (45, 82), (41.5, 64)), arc(66, 48, 19, -38, 38)],
    "bango.explore": [ring(Point(44, 44).buffer(31, quad_segs=32)), line((66.5, 66.5), (87, 87))],
    "bango.agent": [frame, star(47, 53, 23), star(70, 30, 9.5)],
    "bango.todo": [ring(rounded(14, 12, 86, 88, 13)), line((27, 38), (34, 45), (45, 30)), line((56, 38), (72, 38)), line((27, 64), (34, 71), (45, 56)), line((56, 64), (72, 64))],
}

def path(shape):
    out = []
    for poly in getattr(shape, "geoms", [shape]):
        poly = orient(poly.simplify(.03))
        for r in [poly.exterior, *poly.interiors]:
            out.append("M " + " L ".join(f"{x:.2f} {y:.2f}" for x, y in r.coords[:-1]) + " Z")
    return " ".join(out)

template = pathlib.Path(sys.argv[1]).read_text()
for name, parts in SYMBOLS.items():
    d = OUT / f"{name}.symbolset"
    d.mkdir(exist_ok=True)
    svg, n = re.subn(r'(<g id="Regular-M"[^>]*>\s*<path d=")[^"]*(")', lambda m: m[1] + path(unary_union(parts)) + m[2], template)
    assert n == 1
    (d / f"{name}.svg").write_text(svg)
    (d / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}, "symbols": [{"filename": f"{name}.svg", "idiom": "universal"}]}, indent=2))
