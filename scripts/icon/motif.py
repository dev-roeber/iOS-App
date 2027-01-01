"""Motiv des LH2GPX-Icons als reine Geometrie (Fläche 1024 × 1024).

Alle Ausgaben (iOS, Android, Website) entstehen aus diesen Formen.
Benötigt: numpy, shapely, contourpy.
"""
import numpy as np
from contourpy import contour_generator
from shapely import affinity
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import unary_union

S = 1024
CX, CY, R, TIP, TR = 512, 414, 322, 896, 30


def spline(pts, n=40):
    """Catmull-Rom durch alle Punkte."""
    p = np.array(pts, float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        t = np.linspace(0, 1, n, endpoint=False)[:, None]
        a, b, c, d = p[i - 1:i + 3]
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - a - 3 * c + d) * t**3))
    return np.vstack(out + [p[-2:-1]])


def soft(poly, r):
    """Ecken außen abrunden."""
    return poly.buffer(-r, quad_segs=24).buffer(r, quad_segs=24)


pin = unary_union([Point(CX, CY).buffer(R, quad_segs=90), Point(CX, TIP - TR).buffer(TR, quad_segs=40)]).convex_hull
window = pin.buffer(-44, quad_segs=60)
scene = pin.buffer(-22, quad_segs=60)          # reicht unter den Rahmen, damit keine Naht sichtbar wird
frame = pin.difference(window)


def ground(pts):
    top = spline(pts)
    return Polygon([(0, S), *map(tuple, top), (S, S)]).intersection(scene)


def ridge(pts, r=7):
    return soft(Polygon(pts), r).intersection(scene)


main = [(95, 640), (232, 452), (300, 382), (338, 330), (412, 232), (478, 318), (520, 384), (590, 470), (720, 640)]
side = [(430, 640), (560, 462), (606, 412), (668, 338), (716, 398), (760, 440), (900, 640)]
mountain = ridge(main)
mountain2 = ridge(side)
# Lichtseite links, Schattenseite rechts
shade = Polygon([(412, 200), (436, 300), (404, 352), (446, 420), (418, 480), (470, 660), (760, 660), (560, 380)]).intersection(mountain)
shade2 = Polygon([(668, 300), (684, 396), (660, 440), (694, 500), (676, 640), (940, 640), (760, 400)]).intersection(mountain2)
snow = Polygon([(412, 180), (520, 372), (488, 364), (462, 392), (434, 356), (404, 398), (374, 356), (346, 374), (318, 352)]).intersection(mountain)
snow2 = Polygon([(668, 290), (750, 428), (716, 416), (694, 438), (668, 406), (640, 432), (618, 398)]).intersection(mountain2)
snow_shade = snow.intersection(shade)
snow2_shade = snow2.intersection(shade2)

hill1 = ground([(150, 520), (250, 500), (370, 530), (500, 556), (620, 520), (740, 492), (880, 520)])
hill2 = ground([(150, 560), (270, 574), (400, 622), (530, 612), (660, 566), (780, 560), (880, 580)])
hill3 = ground([(150, 610), (290, 660), (420, 716), (560, 706), (690, 640), (800, 610)])

sun = Point(560, 262).buffer(50, quad_segs=60)
moon = sun.difference(Point(584, 246).buffer(44, quad_segs=60))
stars = unary_union([Point(x, y).buffer(r) for x, y, r in
                     [(300, 282, 6), (344, 226, 4.5), (474, 190, 6), (640, 196, 5), (706, 268, 6), (262, 360, 4.5), (648, 290, 4), (540, 168, 4)]])


def conifer(x, y, h):
    w = h * .30
    t = [Polygon([(x, y - h), (x + w * k, y - h * b), (x - w * k, y - h * b)]) for k, b in [(.62, .56), (.84, .32), (1.0, .08)]]
    t.append(box(x - w * .12, y - h * .12, x + w * .12, y))
    return unary_union(t).buffer(1.5)


trees = unary_union([conifer(*t) for t in [(286, 592, 74), (326, 612, 92), (370, 626, 70), (700, 574, 82), (738, 574, 62)]]).intersection(scene)


# Weg: läuft perspektivisch von der Nadelspitze in das Tal zwischen den Gipfeln
way_pts = spline([(512, 900), (506, 830), (462, 766), (462, 706), (532, 664), (594, 628), (590, 592), (548, 572), (530, 556), (536, 541)], 60)


def ribbon(w0, w1, grow=0.0):
    d = np.gradient(way_pts, axis=0)
    n = np.c_[-d[:, 1], d[:, 0]] / np.linalg.norm(d, axis=1)[:, None]
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(way_pts, axis=0), axis=1))]
    s /= s[-1]
    w = (w0 * (1 - s) ** 1.15 + w1) / 2 + grow * (1 - .72 * s)
    return unary_union([LineString(way_pts[i:i + 2]).buffer(w[i], quad_segs=12) for i in range(len(way_pts) - 1)])


way = ribbon(84, 5).intersection(window.buffer(-13))
casing = ribbon(84, 5, 13).intersection(window.buffer(2))

def contour_lines(lo=0, hi=S, width=3.2):
    """Höhenlinien für den Hintergrund, auch über die Fläche hinaus (Android verschiebt die Ebenen)."""
    g = np.linspace(lo - 20, hi + 20, int((hi - lo + 40) / 6))
    x, y = np.meshgrid(g, g)
    z = (1.25 * np.exp(-(((x - 120) / 300)**2 + ((y - 190) / 260)**2)) + 1.1 * np.exp(-(((x - 930) / 260)**2 + ((y - 800) / 330)**2))
         + .8 * np.exp(-(((x - 90) / 230)**2 + ((y - 900) / 240)**2)) + .75 * np.exp(-(((x - 900) / 260)**2 + ((y - 120) / 200)**2))
         + .07 * np.sin(x / 77 + y / 131) + .06 * np.cos(y / 69 - x / 149))
    c = contour_generator(x, y, z)
    return unary_union([LineString(l).buffer(width) for v in np.arange(.2, 1.35, .135) for l in c.lines(v) if len(l) > 12]).intersection(box(lo, lo, hi, hi))


contours = contour_lines()


def path(geom, m=(1, 0, 0), digits=1, tol=.12):
    """Form als SVG-Pfad; m = (Maßstab, dx, dy)."""
    geom = geom.simplify(tol)
    polys = geom.geoms if isinstance(geom, MultiPolygon) or hasattr(geom, 'geoms') else [geom]
    k, dx, dy = m
    f = lambda v: f'{round(v, digits):g}' if digits else f'{v:.0f}'
    out = []
    for p in polys:
        if p.geom_type != 'Polygon' or p.area < 1:
            continue
        for ring in [p.exterior, *p.interiors]:
            out.append('M' + 'L'.join(f'{f(x * k + dx)},{f(y * k + dy)}' for x, y in ring.coords[:-1]) + 'Z')
    return ''.join(out)


SHAPES = dict(pin=pin, scene=scene, frame=frame, mountain=mountain, mountain2=mountain2, shade=shade, shade2=shade2,
              snow=snow, snow2=snow2, snow_shade=snow_shade, snow2_shade=snow2_shade, hill1=hill1, hill2=hill2, hill3=hill3,
              sun=sun, moon=moon, stars=stars, trees=trees, way=way, casing=casing, contours=contours)

# Nadel etwas größer und optisch mittig in die Fläche setzen
ZOOM = 1.06
SHAPES = {k: g if k == 'contours' else affinity.translate(affinity.scale(g, ZOOM, ZOOM, origin=(CX, 494)), 0, 12) for k, g in SHAPES.items()}

# Farbe = ein Ton oder (oben, unten, y-oben, y-unten)
DAY = dict(bg=('#35B37A', '#0B4A36', 0, 1024), contours='#D8FFE6',
           frame=('#FFFFFF', '#F3EBDA', 92, 896),
           scene=('#5CC4EE', '#FFE7B8', 130, 540), sun='#FFD45C',
           mountain2=('#6FA8B4', '#8FC1B8', 340, 560), shade2=('#4E8799', '#77AFAA', 340, 560), snow2='#F4FAFF', snow2_shade='#CFE2F0',
           mountain=('#4F8D9E', '#6FB0A4', 240, 560), shade=('#33697F', '#559686', 240, 560), snow='#FFFFFF', snow_shade='#C9DEEE',
           hill1=('#8ED07A', '#5DB368', 490, 620), hill2=('#55B268', '#2F8F56', 560, 720), trees='#1C6B47', hill3=('#2C8C56', '#135C3E', 620, 860),
           casing='#FFF8E8', way=('#FFB14A', '#F2622A', 530, 840))
NIGHT = dict(bg=('#173A2E', '#050F0C', 0, 1024), contours='#7BE0AE',
             frame=('#DFF3E8', '#A9CDBB', 92, 896),
             scene=('#0A1738', '#3E5F8C', 130, 540), moon='#FFEFC2', stars='#E8F1FF',
             mountain2=('#3F5F82', '#3F6B7C', 340, 560), shade2=('#2C4768', '#2F5668', 340, 560), snow2='#C3D6EC', snow2_shade='#8FA9C8',
             mountain=('#2F4E72', '#33606F', 240, 560), shade=('#1E3655', '#234A59', 240, 560), snow='#DCE9F8', snow_shade='#93ACCB',
             hill1=('#2F6E5E', '#245A4C', 490, 620), hill2=('#1F5445', '#174537', 560, 720), trees='#0B2A22', hill3=('#143D31', '#0A241D', 620, 860),
             casing='#FFE9C9', way=('#FFC061', '#FF6B2C', 530, 840))
LAND = ['scene', 'stars', 'sun', 'moon', 'mountain2', 'shade2', 'snow2', 'snow2_shade', 'mountain', 'shade', 'snow', 'snow_shade', 'hill1', 'hill2', 'trees', 'hill3']


def svg(names, colors, size=S, bg=False, contour_opacity=.16, digits=1, tol=.12):
    defs, body = [], []

    def paint(name):
        c = colors[name]
        if isinstance(c, str):
            return c
        defs.append(f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="0" y1="{c[2]}" x2="0" y2="{c[3]}"><stop offset="0" stop-color="{c[0]}"/><stop offset="1" stop-color="{c[1]}"/></linearGradient>')
        return f'url(#{name})'
    if bg:
        body.append(f'<rect width="{S}" height="{S}" fill="{paint("bg")}"/>')
    for n in names:
        if n in colors:
            o = f' fill-opacity="{contour_opacity}"' if n == 'contours' and contour_opacity < 1 else ''
            body.append(f'<path fill="{paint(n)}"{o} fill-rule="evenodd" d="{path(SHAPES[n], digits=digits, tol=tol)}"/>')
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {S} {S}"><defs>{"".join(defs)}</defs>{"".join(body)}</svg>\n'
