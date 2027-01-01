"""Schreibt Logo und App-Symbole der Website: python3 scripts/icon/web.py <Pfad zu dist>

mark.svg entsteht direkt; die PNG-Dateien rendert Chromium über Playwright (node).
"""
import json
import pathlib
import subprocess
import sys

import motif as m

dist = pathlib.Path(sys.argv[1]).resolve()
x0, y0, x1, y1 = m.SHAPES['pin'].bounds
FRAME = {**m.DAY, 'frame': ('#3CC389', '#14764F', 92, 920)}     # grün: auf hellem und dunklem Grund lesbar
pin = m.svg([*m.LAND, 'frame', 'casing', 'way'], FRAME, digits=0, tol=.5)
h = y1 - y0
w = x1 - x0
(dist / 'mark.svg').write_text(pin.replace(f'width="{m.S}" height="{m.S}" viewBox="0 0 {m.S} {m.S}"', f'viewBox="{x0:.0f} {y0:.0f} {w:.0f} {h:.0f}"'))
full = m.svg(['contours', *m.LAND, 'frame', 'casing', 'way'], m.DAY, bg=True)
# maskable: Nadel im inneren Kreis von 80 %, Höhenlinien bis zum Rand
body = m.svg([*m.LAND, 'frame', 'casing', 'way'], m.DAY)
back = m.svg(['contours'], m.DAY, bg=True)
mask = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{back}<g transform="translate(512 512) scale(.88) translate(-512 -{(y0 + y1) / 2:.1f})">{body}</g></svg>'
jobs = {'app-180.png': (full, 180), 'app-192.png': (full, 192), 'app-512.png': (full, 512), 'app-maskable-512.png': (mask, 512), 'icon.png': (full, 180)}
js = '''const {chromium}=require('playwright'),fs=require('fs');(async()=>{const b=await chromium.launch(),j=JSON.parse(fs.readFileSync(0));
for(const [f,[svg,s]] of Object.entries(j)){const p=await b.newPage({viewport:{width:s,height:s}});await p.setContent('<body style="margin:0"><img style="display:block" width='+s+' height='+s+' src="data:image/svg+xml;base64,'+Buffer.from(svg).toString('base64')+'">');await p.waitForFunction(()=>document.images[0].complete);await p.screenshot({path:f});await p.close()}await b.close()})()'''
subprocess.run(['node', '-e', js], input=json.dumps({str(dist / n): v for n, v in jobs.items()}).encode(), check=True)
