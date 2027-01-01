"""Schreibt LH2GPX/AppIcon.icon (Icon-Composer-Format, iOS 26 und neuer; Xcode leitet ältere Fassungen daraus ab)."""
import json
import pathlib
import shutil

import motif as m

root = pathlib.Path(__file__).resolve().parents[2] / 'LH2GPX' / 'AppIcon.icon'
shutil.rmtree(root, ignore_errors=True)
(root / 'Assets').mkdir(parents=True)


def asset(name, shapes, colors, **kw):
    (root / 'Assets' / name).write_text(m.svg(shapes, colors, **kw))
    return name


def rgb(h):
    return 'srgb:' + ','.join(f'{int(h[i:i + 2], 16) / 255:.5f}' for i in (1, 3, 5)) + ',1.00000'


def gradient(c):
    return {'linear-gradient': [rgb(c[0]), rgb(c[1])], 'orientation': {'start': {'x': .5, 'y': 0}, 'stop': {'x': .5, 'y': 1}}}


def layer(name, image, glass, **kw):
    return {'glass': glass, 'image-name': image, 'name': name, **kw}


def only(*shown):
    """Ebene nur in den genannten Darstellungen zeigen (None = Standard)."""
    return {'hidden-specializations': [{'value': None not in shown}] + [{'appearance': a, 'value': a not in shown} for a in ('dark', 'tinted')]}


icon = {
    'fill-specializations': [{'value': gradient(m.DAY['bg'])}, {'appearance': 'dark', 'value': gradient(m.NIGHT['bg'])}],
    # oberste Gruppe zuerst
    'groups': [
        {'name': 'Weg', 'specular': True, 'shadow': {'kind': 'neutral', 'opacity': .35}, 'translucency': {'enabled': False, 'value': .5},
         'layers': [layer('Weg', asset('4-weg.svg', ['way'], m.DAY), True),
                    layer('Wegrand', asset('3-wegrand.svg', ['casing'], m.DAY), False)]},
        {'name': 'Rahmen', 'specular': True, 'shadow': {'kind': 'neutral', 'opacity': .5}, 'translucency': {'enabled': False, 'value': .5},
         'layers': [layer('Rahmen', asset('2-rahmen.svg', ['frame'], m.DAY), True)]},
        {'name': 'Landschaft', 'specular': False, 'shadow': {'kind': 'none', 'opacity': .5}, 'translucency': {'enabled': False, 'value': .5},
         'layers': [layer('Tag', asset('1-tag.svg', m.LAND, m.DAY), False, **only(None)),
                    layer('Nacht', asset('1-nacht.svg', m.LAND, m.NIGHT), False, **only('dark', 'tinted'))]},
        {'name': 'Hoehenlinien', 'specular': False, 'shadow': {'kind': 'none', 'opacity': .5}, 'translucency': {'enabled': False, 'value': .5},
         'layers': [layer('Hoehenlinien', asset('0-hoehenlinien.svg', ['contours'], m.DAY, contour_opacity=1), False, opacity=.16)]},
    ],
    'supported-platforms': {'squares': 'shared'},
}
(root / 'icon.json').write_text(json.dumps(icon, indent=2, ensure_ascii=False) + '\n')
