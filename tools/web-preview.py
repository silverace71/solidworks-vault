#!/usr/bin/env python3
"""Local read-only mock UI preview. No production connection or real CAD files."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
from urllib.parse import urlsplit

WEB = Path(__file__).resolve().parents[1] / 'server/linux/invites/web'
NAMES = {'Chassis':['Main frame.SLDASM','Front bulkhead.SLDPRT','Engine mount.SLDPRT','Steering bracket.SLDPRT','Floor panel.SLDPRT'], 'Suspension/Front':['Front suspension.SLDASM','Upright LH.SLDPRT','Upper control arm.SLDPRT','Lower control arm.SLDPRT','Pushrod.SLDPRT'], 'Powertrain':['Powertrain assembly.SLDASM','Cooling manifold.SLDPRT','Radiator mount.SLDPRT','Chain guard.SLDPRT'], 'Aerodynamics':['Front wing.SLDASM','Endplate.SLDPRT','Rear wing.SLDASM','Diffuser.SLDPRT'], 'Drawings':['Steering bracket.SLDDRW','Upright LH.SLDDRW']}
FILES = []
for folder, names in NAMES.items():
    for name in names:
        n=len(FILES)
        FILES.append(dict(path=f'{folder}/{name}',version=n%5+1,state=['WIP','InReview','Released'][n%3],size=362100+n*12100,thumb=False,by='demo',at='2026-11-26T15:30:00Z',comment='Preview data; no live vault connection',properties={'Material':'Aluminum 6061-T6','Part number':f'DEMO-{n+1:03}'},oid='a'*64))
INDEX=dict(commit='a'*40,team='Preview',vault='Engineering preview',vaultUrl='https://preview.invalid/team/cad',states=['WIP','InReview','Released','Obsolete'],files=FILES)

class Handler(SimpleHTTPRequestHandler):
    def __init__(self,*args,**kwargs): super().__init__(*args,directory=str(WEB),**kwargs)
    def do_GET(self):
        route=urlsplit(self.path).path
        if route in ('/logo.svg','/logo-light.svg'): self.path='/icon.svg'; return super().do_GET()
        payload={'/api/me':dict(login='demo',fullName='Preview user',team='Preview',admin=False,cacheScope='demo'),'/api/index':INDEX,'/api/locks':{'locks':[]},'/api/cars':{'cars':[]},'/api/history':{'versions':[]},'/api/reviews':{'reviews':[]},'/api/leads':{'leads':[]}}.get(route)
        if payload is None:
            if route.startswith('/api/'): return self.send_error(404,'Mock endpoint not implemented')
            if route not in ('/','/index.html','/app.css','/app.js','/fuzzy.js','/icon.svg'): return self.send_error(404)
            return super().do_GET()
        data=json.dumps(payload).encode(); self.send_response(200); self.send_header('Content-Type','application/json'); self.send_header('Cache-Control','no-store'); self.send_header('Content-Length',str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_POST(self): self.send_error(403,'Read-only local preview: mutations are disabled')

if __name__=='__main__':
    print('Read-only UI preview: http://127.0.0.1:8765 (Ctrl+C to stop)',flush=True)
    ThreadingHTTPServer(('127.0.0.1',8765),Handler).serve_forever()
