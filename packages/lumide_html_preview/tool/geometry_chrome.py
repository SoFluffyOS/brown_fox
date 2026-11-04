#!/usr/bin/env python3 -I
"""Records headless Chrome's border boxes of a saved page's elements.

    geometry_chrome.py CHROME SITE_DIR COLLECT_JS OUT_JSON WIDTH HEIGHT FONT_DELAY_MS

Serves SITE_DIR from loopback as tool/compare.sh does with SHOT_HTTP=1 (UTF-8
pages, font files held FONT_DELAY_MS), keeps Chrome offline otherwise, lets
the page run for 4000 ms of virtual time as compare.sh's screenshot does,
then evaluates COLLECT_JS over the DevTools protocol and writes its answer to
OUT_JSON. The page is left unchanged: nothing is injected into it.
"""
import base64
import functools
import http.server
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

chrome, site, collect_path, out, width, height, font_delay = sys.argv[1:8]
collect = open(collect_path, encoding='utf-8').read()
font_suffixes = ('.woff2', '.woff', '.ttf', '.otf', '.eot')


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      '.html': 'text/html; charset=utf-8',
                      '.htm': 'text/html; charset=utf-8'}

    def do_GET(self):
        if self.path.split('?')[0].lower().endswith(font_suffixes):
            time.sleep(int(font_delay) / 1000)
        return super().do_GET()

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(
    ('127.0.0.1', 0), functools.partial(Handler, directory=site))
threading.Thread(target=server.serve_forever, daemon=True).start()
url = f'http://127.0.0.1:{server.server_address[1]}/index.html'

profile = tempfile.mkdtemp(prefix='geometry_chrome.')
proc = subprocess.Popen(
    ['env', '-u', 'DISPLAY', chrome, '--headless=new', '--no-sandbox',
     '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
     '--run-all-compositor-stages-before-draw',
     '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',
     '--user-data-dir=' + profile, '--remote-debugging-port=0',
     f'--window-size={width},{height}', 'about:blank'],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    port_file = os.path.join(profile, 'DevToolsActivePort')
    for _ in range(200):
        if os.path.exists(port_file) and open(port_file).read().strip():
            break
        time.sleep(0.1)
    port = int(open(port_file).read().split()[0])
    target = None
    for _ in range(100):
        try:
            listed = json.load(urllib.request.urlopen(f'http://127.0.0.1:{port}/json'))
            pages = [entry for entry in listed if entry['type'] == 'page']
            if pages:
                target = pages[0]
                break
        except OSError:
            pass
        time.sleep(0.2)
    path = target['webSocketDebuggerUrl'].split(f':{port}')[1]
    sock = socket.create_connection(('127.0.0.1', port))
    sock.settimeout(60)
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall((f'GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n'
                  'Upgrade: websocket\r\nConnection: Upgrade\r\n'
                  f'Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n'
                  ).encode())
    buffer = b''
    while b'\r\n\r\n' not in buffer:
        buffer += sock.recv(4096)
    buffer = buffer.split(b'\r\n\r\n', 1)[1]

    def send(message):
        data = json.dumps(message).encode()
        header = bytearray([0x81])
        size = len(data)
        if size < 126:
            header.append(0x80 | size)
        elif size < 65536:
            header.append(0x80 | 126)
            header += struct.pack('>H', size)
        else:
            header.append(0x80 | 127)
            header += struct.pack('>Q', size)
        mask = os.urandom(4)
        header += mask
        sock.sendall(bytes(header) + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def take(count):
        global buffer
        while len(buffer) < count:
            buffer += sock.recv(65536)
        head, buffer = buffer[:count], buffer[count:]
        return head

    def receive():
        message = b''
        while True:
            first, second = take(2)
            size = second & 0x7f
            if size == 126:
                size = struct.unpack('>H', take(2))[0]
            elif size == 127:
                size = struct.unpack('>Q', take(8))[0]
            message += take(size)
            if first & 0x80:
                return json.loads(message.decode())

    counter = [0]
    events = []

    def call(method, params=None):
        counter[0] += 1
        send({'id': counter[0], 'method': method, 'params': params or {}})
        while True:
            message = receive()
            if message.get('id') == counter[0]:
                return message
            if 'method' in message:
                events.append(message['method'])

    call('Page.enable')
    # The window's size holds the browser's own frame too: the page is
    # given exactly the viewport, as the engine is.
    call('Emulation.setDeviceMetricsOverride',
         {'width': int(width), 'height': int(height), 'deviceScaleFactor': 1,
          'mobile': False})
    # Time stands still from before the page starts, so the whole budget is
    # the page's.
    call('Emulation.setVirtualTimePolicy', {'policy': 'pause'})
    call('Page.navigate', {'url': url})
    events.clear()
    call('Emulation.setVirtualTimePolicy',
         {'policy': 'pauseIfNetworkFetchesPending', 'budget': 4000})
    deadline = time.time() + 40
    sock.settimeout(5)
    while 'Emulation.virtualTimeBudgetExpired' not in events and time.time() < deadline:
        try:
            message = receive()
        except socket.timeout:
            continue
        if 'method' in message:
            events.append(message['method'])
    sock.settimeout(60)
    if os.environ.get('GEO_DEBUG'):
        print(events, call('Runtime.evaluate', {'expression': 'location.href+" "+document.readyState', 'returnByValue': True}))
    result = call('Runtime.evaluate', {'expression': collect, 'returnByValue': True})
    value = result.get('result', {}).get('result', {}).get('value')
    if not value:
        sys.exit(f'Chrome gave no geometry for {site}: {json.dumps(result)[:400]}')
    with open(out, 'w', encoding='utf-8') as f:
        f.write(value)
    expired = 'Emulation.virtualTimeBudgetExpired' in events
    print(f'chrome geometry of {site}'
          f'{"" if expired else " (virtual time budget did not expire in 40 s)"}')
finally:
    proc.terminate()
    try:
        proc.wait(10)
    except subprocess.TimeoutExpired:
        proc.kill()
    shutil.rmtree(profile, ignore_errors=True)
    server.shutdown()
