#!/usr/bin/env python3
# Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
# SPDX-License-Identifier: Apache-2.0
"""Local pages that exercise what a browser shell must handle.

  python3 tools/testsite/server.py        http on 8080, self-signed https on 8443
  hdc rport tcp:8080 tcp:8080             make both reachable on the device
  hdc rport tcp:8443 tcp:8443             as http://localhost:8080

Pages report what happened with report(name, value). The server prints each
report and serves them all at /reports, so a script can check a result that is
visible only inside a page. The server listens on this machine only.
"""
import argparse
import base64
import json
import os
import ssl
import struct
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

REPORTS = []
REQUESTS = []
MENDED = [False]  # /mend ends the loss of connections, /clear brings it back
SENT = [0]  # bytes of files, to tell a resumed download from one that started over

STYLE = """<meta name=viewport content="width=device-width,initial-scale=1">
<style>body{font:18px sans-serif;margin:16px}button,a.b,input,select{display:block;width:100%;box-sizing:border-box;
margin:10px 0;padding:14px;font-size:18px;text-align:center}#log{white-space:pre-wrap;font:14px monospace}</style>
<script>
function report(name, value){
  const line=name+'='+value; const el=document.getElementById('log'); if(el) el.textContent+=line+'\\n';
  fetch('/report?name='+encodeURIComponent(name)+'&value='+encodeURIComponent(value),{method:'POST'});
}
</script>"""

PAGES = {
    "dialogs": """<h1>Dialogs</h1>
<button onclick="alert('alert text');report('alert','closed')">Alert</button>
<button onclick="report('confirm',confirm('confirm text'))">Confirm</button>
<button onclick="report('prompt',prompt('prompt text','default'))">Prompt</button>
<button onclick="alert('first');report('pair1','closed');alert('second');report('pair2','closed')">Two alerts</button>
<button onclick="navigator.geolocation.getCurrentPosition(()=>report('geo','ok'),e=>report('geo',e.code));
navigator.mediaDevices.getUserMedia({video:true}).then(()=>report('cam','ok'),e=>report('cam',e.name))">Two permissions</button>
<button onclick="window.onbeforeunload=e=>{e.preventDefault();return 'x'};report('guard','on')">Guard this page</button>""",
    "popups": """<h1>Pop-ups</h1>
<button onclick="report('tap',!!window.open('/page/1'))">Open on tap</button>
<a class=b href="/page/2" target=_blank>Link to a new tab</a>
<button onclick="setTimeout(()=>report('late',!!window.open('/page/3')),7000)">Open 7 s after a tap</button>
<script>setTimeout(()=>report('unasked',!!window.open('/page/4')),500)</script>""",
    "downloads": """<h1>Downloads</h1>
<a class=b href="/file/small.txt?size=2000">Small text</a>
<a class=b href="/file/slow.bin?size=5000000&rate=50000">5 MB, slowly</a>
<a class=b href="/file/picture.png?size=0">Picture</a>
<a class=b href="/file/broken.bin?size=100000&cut=50000">Connection lost half way</a>
<a class=b href="/file/mended.bin?size=100000&cut=50000&mend=1">Connection lost until mended</a>""",
    "picture": """<h1>Picture</h1><img id=i src="/picture.png" style="width:100%">""",
    "frame": """<h1>Frame</h1><iframe src="http://127.0.0.1:8080/page/5"></iframe>
<button onclick="history.pushState(0,'','/frame?moved')">Change the address</button>
<script>addEventListener('devicemotion',()=>{})</script>""",
    "moving": """<h1>Moving</h1><script>let n=0;setInterval(()=>history.replaceState(0,'','/moving?'+n++),300)</script>""",
    "twopopups": """<h1>Two pop-ups</h1><script>setTimeout(()=>window.open('/page/8'),300);
setTimeout(()=>{window.open('/page/9');report('both','asked')},1500)</script>""",
    "links": """<h1>Links</h1><a class=b href="mailto:new@example.org" target=_blank>Mail in a new window</a><a class=b href="/page/2">Plain link</a>
<a class=b href="mailto:someone@example.org">Mail link</a><a class=b href="oniro-nothing:x">Unknown app</a>
<p style="font-size:30px">Selectable</p>
<iframe src="data:text/html,<script>location='oniro-frame:x'</script>" hidden></iframe>""",
    "permission": """<h1>Permission</h1>
<button onclick="navigator.mediaDevices.getUserMedia({video:true}).then(s=>{s.getTracks()[0].stop();report('cam','ok')},
e=>report('cam',e.name))">Ask for the camera</button>""",
    "upload": """<h1>Upload</h1><input id=f type=file multiple>
<script>f.onchange=()=>report('upload',[...f.files].map(x=>x.name+':'+x.size).join(','))</script>""",
    "media": """<h1>Media</h1>
<video id=v controls playsinline loop src="/tone.wav" style="width:100%;height:180px;background:#246"></video>
<button onclick="v.play().then(()=>report('play','ok'),e=>report('play',e.name))">Play</button>
<button onclick="v.requestFullscreen().then(()=>report('fullscreen','ok'),e=>report('fullscreen',e.name))">Fullscreen</button>
<button onclick="media({audio:true})">Microphone</button><button onclick="media({video:true})">Camera</button>
<button onclick="call()">Loopback call</button>
<div id=log></div><script>
document.onfullscreenchange=()=>report('fullscreenchange',!!document.fullscreenElement);
document.onvisibilitychange=()=>report('visibility',document.visibilityState);
setInterval(()=>{if(!v.paused)report('position',v.currentTime.toFixed(1))},3000);
async function level(stream){const c=new AudioContext(),a=c.createAnalyser();c.createMediaStreamSource(stream).connect(a);
 const d=new Float32Array(a.fftSize);let peak=0;for(let i=0;i<30;i++){await new Promise(r=>setTimeout(r,100));
 a.getFloatTimeDomainData(d);for(const x of d)peak=Math.max(peak,Math.abs(x))}return peak.toFixed(4)}
async function media(what){try{const s=await navigator.mediaDevices.getUserMedia(what);
 const t=s.getTracks()[0];report('media',t.kind+':'+t.readyState+':'+JSON.stringify(t.getSettings()));
 if(what.audio)report('miclevel',await level(s));
 if(what.video){const w=document.createElement('video');w.srcObject=s;w.muted=true;await w.play();
  report('camsize',w.videoWidth+'x'+w.videoHeight)}
 s.getTracks().forEach(t=>t.stop())}catch(e){report('media',e.name+':'+e.message)}}
async function call(){try{const s=await navigator.mediaDevices.getUserMedia({audio:true,video:true});
 const a=new RTCPeerConnection(),b=new RTCPeerConnection();a.onicecandidate=e=>b.addIceCandidate(e.candidate);
 b.onicecandidate=e=>a.addIceCandidate(e.candidate);const got=new MediaStream();b.ontrack=e=>got.addTrack(e.track);
 s.getTracks().forEach(t=>a.addTrack(t,s));await a.setLocalDescription(await a.createOffer());
 await b.setRemoteDescription(a.localDescription);await b.setLocalDescription(await b.createAnswer());
 await a.setRemoteDescription(b.localDescription);await new Promise(r=>setTimeout(r,4000));
 let bytes={};(await b.getStats()).forEach(x=>{if(x.type==='inbound-rtp')bytes[x.kind]=x.bytesReceived});
 report('call',a.connectionState+':'+JSON.stringify(bytes));s.getTracks().forEach(t=>t.stop());a.close();b.close();
 }catch(e){report('call',e.name+':'+e.message)}}</script>""",
    # ?mark=name looks for traces of an earlier visit, ?mark=name&write leaves them.
    "storage": """<h1>Storage</h1><div id=log></div><script>
(async()=>{const query=new URLSearchParams(location.search),mark=query.get('mark')||'mark';
const seen={cookie:document.cookie.includes(mark+'='),deep:document.cookie.includes(mark+'-deep='),local:!!localStorage[mark],
 idb:(await indexedDB.databases()).some(d=>d.name===mark),cache:await caches.has(mark)};
report('seen',JSON.stringify(seen));
report('cached',await (await fetch('/counter?'+mark,{cache:'force-cache'})).text());
if(query.has('write')){document.cookie=mark+'=1;max-age=86400';document.cookie=mark+'-deep=1;path=/storage;max-age=86400';
 if(location.protocol==='https:')document.cookie='__Host-'+mark+'=1;path=/;secure;max-age=86400';localStorage[mark]=1;
 indexedDB.open(mark);await caches.open(mark);report('wrote','yes')}})()</script>""",
    "ads": """<h1>Ad blocking</h1><div class="ad-banner" id=hidden>element rule target</div>
<img id=i src="/adserver/banner.png"><div id=log></div><script>
addEventListener('load',async()=>{
 report('adimage',i.naturalWidth>0?'loaded':'blocked');
 report('adscript',await fetch('/adserver/track.js').then(()=>'loaded',()=>'blocked'));
 report('content',await fetch('/plain.txt').then(()=>'loaded',()=>'blocked'));
 report('element',getComputedStyle(hidden).display);
 const t=performance.getEntriesByType('navigation')[0];report('load',Math.round(t.loadEventStart))})</script>""",
    "cookies": """<h1>Third-party cookie</h1><iframe src="https://localhost:8443/third"></iframe>""",
}


def png():
    import zlib
    raw = b"".join(b"\0" + b"\x20\x60\xc0" * 64 for _ in range(64))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def tone(seconds=10, rate=8000):
    import math
    data = b"".join(struct.pack("<h", int(3000 * math.sin(i * 440 * 6.283 / rate))) for i in range(seconds * rate))
    return (b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVEfmt " +
            struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16) + b"data" + struct.pack("<I", len(data)) + data)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    counter = 0

    def log_message(self, *args):
        pass

    def send(self, body, kind="text/html; charset=utf-8", status=200, headers=()):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        url = urlparse(self.path)
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if url.path == "/report":
            query = parse_qs(url.query, keep_blank_values=True)
            REPORTS.append({"name": query["name"][0], "value": query["value"][0]})
            print(f"{query['name'][0]}={query['value'][0]}", flush=True)
        self.send("ok", "text/plain")

    def do_GET(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        name = url.path.strip("/")
        REQUESTS.append({"path": self.path, "ua": self.headers.get("User-Agent"), "cookie": self.headers.get("Cookie"), "range": self.headers.get("Range")})
        if name == "":
            links = "".join(f'<a class=b href="/{page}">{page}</a>' for page in PAGES)
            self.send(f"<title>Test site</title>{STYLE}<h1>Test site</h1>{links}"
                      '<a class=b href="/page/1">history</a><a class=b href="https://localhost:8443/">bad certificate</a>')
        elif name in PAGES:
            self.send(f"<title>{name}</title>{STYLE}{PAGES[name]}")
        elif name.startswith("page/"):
            n = int(name[5:])
            self.send(f'<title>Page {n}</title>{STYLE}<h1>Page {n}</h1><a class=b href="/page/{n + 1}">Next page</a>')
        elif name == "auth":
            if self.headers.get("Authorization") == "Basic " + base64.b64encode(b"user:secret").decode():
                self.send(f"<title>Signed in</title>{STYLE}<h1>Signed in</h1>")
            else:
                self.send(f"<title>Refused</title>{STYLE}<h1>Refused</h1>", status=401,
                          headers=[("WWW-Authenticate", 'Basic realm="Test realm"')])
        elif name == "third":
            self.send("third party", headers=[("Set-Cookie", "third=1; SameSite=None; Secure; Max-Age=86400")])
        elif name == "counter":
            Handler.counter += 1
            self.send(str(Handler.counter), "text/plain", headers=[("Cache-Control", "max-age=86400")])
        elif name == "tone.wav":
            self.send(tone(), "audio/wav")
        elif name in ("reports", "requests"):
            self.send(json.dumps(REPORTS if name == "reports" else REQUESTS), "application/json")
        elif name == "sent":
            self.send(str(SENT[0]), "text/plain")
        elif name == "clear":
            SENT[0] = 0
            REPORTS.clear()
            REQUESTS.clear()
            MENDED[0] = False
            self.send("ok", "text/plain")
        elif name == "mend":
            MENDED[0] = True
            self.send("ok", "text/plain")
        elif name.startswith("file/"):
            self.send_file(name[5:], query)
        elif name.endswith(".png"):
            self.send(png(), "image/png")
        elif name.endswith((".js", ".txt")):
            self.send("1", "text/plain")
        else:
            self.send("not found", "text/plain", 404)

    def send_file(self, name, query):
        size = int(query.get("size", ["0"])[0])
        rate = int(query.get("rate", ["0"])[0])
        cut = int(query.get("cut", ["0"])[0])
        if "mend" in query and MENDED[0]:
            cut = 0
        body = png() if name.endswith(".png") else bytes(ord("a") + i % 26 for i in range(size))
        start = 0
        span = self.headers.get("Range", "")
        if span.startswith("bytes=") and span[6:].split("-")[0].isdigit():
            start = min(int(span[6:].split("-")[0]), len(body))
        self.send_response(206 if start else 200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("ETag", f'"{name}-{size}"')
        if start:
            self.send_header("Content-Range", f"bytes {start}-{len(body) - 1}/{len(body)}")
        self.send_header("Content-Length", str(len(body) - start))
        self.end_headers()
        step = rate // 10 or 65536
        for at in range(start, len(body), step):
            if cut and at >= cut:
                self.close_connection = True
                return
            try:
                self.wfile.write(body[at:at + step])
                SENT[0] += len(body[at:at + step])
            except (BrokenPipeError, ConnectionResetError):  # paused or cancelled
                self.close_connection = True
                return
            if rate:
                time.sleep(0.1)


def certificate(folder):
    cert, key = os.path.join(folder, "cert.pem"), os.path.join(folder, "key.pem")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost",
                    "-keyout", key, "-out", cert], check=True, capture_output=True)
    return cert, key


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--http", type=int, default=8080)
    parser.add_argument("--https", type=int, default=8443)
    args = parser.parse_args()
    secure = ThreadingHTTPServer(("127.0.0.1", args.https), Handler)
    with tempfile.TemporaryDirectory() as folder:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(*certificate(folder))
    secure.socket = context.wrap_socket(secure.socket, server_side=True)
    threading.Thread(target=secure.serve_forever, daemon=True).start()
    print(f"http://localhost:{args.http} and https://localhost:{args.https}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", args.http), Handler).serve_forever()


if __name__ == "__main__":
    main()
