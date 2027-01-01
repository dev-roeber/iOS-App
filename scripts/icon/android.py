"""Schreibt die Vektorebenen des Android-Icons: python3 scripts/icon/android.py <Pfad zu app/src/main/res>"""
import pathlib
import sys

import motif as m
from shapely import affinity
from shapely.ops import unary_union

res = pathlib.Path(sys.argv[1]) / 'drawable'
G = m.SHAPES
x0, y0, x1, y1 = G['pin'].bounds
HEAD = '<vector xmlns:android="http://schemas.android.com/apk/res/android"{x}\n    android:width="{w}dp"\n    android:height="{w}dp"\n    android:viewportWidth="{w}"\n    android:viewportHeight="{w}">\n'


def place(height, size):
    k = height / (y1 - y0)
    return k, size / 2 - k * (x0 + x1) / 2, size / 2 - k * (y0 + y1) / 2


def draw(geom, color, t, alpha=None, digits=2):
    d = m.path(geom, t, digits, .25)
    a = f'\n        android:fillAlpha="{alpha}"' if alpha else ''
    if isinstance(color, str):
        return f'    <path\n        android:fillColor="{color}"{a}\n        android:fillType="evenOdd"\n        android:pathData="{d}" />\n'
    k, _, dy = t
    return (f'    <path\n        android:fillType="evenOdd"\n        android:pathData="{d}">\n        <aapt:attr name="android:fillColor">\n'
            f'            <gradient android:type="linear" android:startX="0" android:startY="{color[2] * k + dy:.2f}" android:endX="0" android:endY="{color[3] * k + dy:.2f}"\n'
            f'                android:startColor="{color[0]}" android:endColor="{color[1]}" />\n        </aapt:attr>\n    </path>\n')


def write(name, body, size=108, tint=False):
    extra = '\n    xmlns:aapt="http://schemas.android.com/aapt"' if 'aapt:' in body else ''
    (res / name).write_text('<?xml version="1.0" encoding="utf-8"?>\n<!-- Erzeugt: iOS-App/scripts/icon/android.py -->\n' + HEAD.format(w=size, x=extra) + body + '</vector>\n')


# Sichtbar sind die mittleren 72 dp; 1024 Einheiten entsprechen diesem Ausschnitt.
bt = (72 / 1024, 18, 18)
write('ic_launcher_background.xml', draw(m.box(-256, -256, 1280, 1280), m.DAY['bg'], bt) + draw(m.contour_lines(-256, 1280, 3.6), m.DAY['contours'], bt, .16))
ft = place(61, 108)          # Schutzbereich 66 dp
write('ic_launcher_foreground.xml', ''.join(draw(G[n], m.DAY[n], ft) for n in [*m.LAND, 'frame', 'casing', 'way'] if n in m.DAY))

# Ein Farbton: Android färbt nach Hintergrundbild
inner = affinity.scale(G['pin'], .84, .84, origin=(512, 480))
land = unary_union([G['hill1'], G['hill2'], G['hill3']]).intersection(inner).difference(G['casing'])
peaks = unary_union([G['mountain'], G['mountain2']]).intersection(inner).difference(unary_union([G['hill1'], G['snow'], G['snow2']]).buffer(5))
mono = [(G['frame'], None), (G['way'], None), (unary_union([G['snow'], G['snow2'], G['sun']]), None), (peaks, .55), (land, .3)]
write('ic_launcher_monochrome.xml', ''.join(draw(g, '#FFFFFF', ft, a) for g, a in mono))

# Statusleiste, 24 dp: nur Nadel, Gipfel und Weg
st = place(22, 24)
hole = G['pin'].buffer(-78)
ridge = unary_union([G['mountain'], G['mountain2'], G['hill1']]).intersection(hole.buffer(20)).difference(G['way'].buffer(13))
write('ic_stat_route.xml', draw(unary_union([G['pin'].difference(hole), ridge]), '#FFFFFF', st, digits=3), 24)
