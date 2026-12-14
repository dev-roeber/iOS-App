# Usage: python3 ci_scripts/pack_borders.py ne_10m_admin_0_countries.geojson EMPTY_DIRECTORY
# Source and checksum in docs/AI-ARCHITECTURE.md. Never append to an existing dataset.
import json,sys,struct,os
if os.listdir(sys.argv[2]): raise SystemExit("Expected an empty directory")
for f in json.load(open(sys.argv[1]))['features']:
 p=f['properties']; c=p.get('ISO_A2_EH') or p.get('iso_3166_2','')
 if not ((len(c)==2 and c.isalpha()) or (c.startswith('DE-') and len(c)==5 and c[3:].isalpha())):continue
 g=f['geometry'];polys=g['coordinates'] if g['type']=='MultiPolygon' else [g['coordinates']]
 with open(os.path.join(sys.argv[2],c+'.bin'),'ab') as out:
  for poly in polys:
   out.write(struct.pack('<I',len(poly)))
   for ring in poly:
    out.write(struct.pack('<I',len(ring)))
    for x,y in ring:out.write(struct.pack('<ii',round(x*1e6),round(y*1e6)))
