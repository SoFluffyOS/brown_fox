#!/usr/bin/env python3 -I
"""Lets headless Chrome run a saved page as the engine's tools run it, then
takes its screenshot, its element geometry, or both.

    chrome_capture.py CHROME SITE_DIR WIDTH HEIGHT [--http] [--offline]
        [--font-delay MS] [--budget MS] [--png OUT_PNG]
        [--collect COLLECT_JS --json OUT_JSON]

With --http SITE_DIR is served from loopback (UTF-8 pages, font files held
--font-delay ms, so they arrive after the page's scripts have run), otherwise
the page is opened from file://. --offline keeps Chrome off every other host.

The page's clock is Chrome's virtual time, paused while files are fetched,
and it moves in frames: 16 ms of it, then one drawn frame, --budget ms in
all (default 4000). Chrome's own --virtual-time-budget lets the clock run
far ahead of the frames, which come on real time: requestAnimationFrame ran
once or never in 4 s of the page's time, so a chart that animates its way in
was shot at its first frame and CSS animations stood at their start, while
the engine's settled clock draws every frame. A frame per 16 ms is how the
engine's tools (shot_settle.dart) tick a page, so both reach the end of an
animation at the same moment of the page. The page is left unchanged:
nothing is injected into it.
"""
import argparse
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

parser = argparse.ArgumentParser()
parser.add_argument('chrome')
parser.add_argument('site')
parser.add_argument('width', type=int)
parser.add_argument('height', type=int)
parser.add_argument('--http', action='store_true')
parser.add_argument('--offline', action='store_true')
parser.add_argument('--font-delay', type=int, default=300)
parser.add_argument('--budget', type=int, default=4000)
parser.add_argument('--png')
parser.add_argument('--collect')
parser.add_argument('--json')
options = parser.parse_args()

frame_ms = 16
# A page that holds a fetch open forever, or a frame that never comes,
# must not hold the capture: past these the page runs on real time.
step_timeout = 5
wall_limit = 60
font_suffixes = ('.woff2', '.woff', '.ttf', '.otf', '.eot')


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      '.html': 'text/html; charset=utf-8',
                      '.htm': 'text/html; charset=utf-8'}

    def do_GET(self):
        if self.path.split('?')[0].lower().endswith(font_suffixes):
            time.sleep(options.font_delay / 1000)
        return super().do_GET()

    def log_message(self, *args):
        pass


server = None
url = 'file://' + os.path.join(os.path.realpath(options.site), 'index.html')
if options.http:
    server = http.server.ThreadingHTTPServer(
        ('127.0.0.1', 0), functools.partial(Handler, directory=options.site))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f'http://127.0.0.1:{server.server_address[1]}/index.html'

flags = ['--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars',
         '--force-device-scale-factor=1',
         '--run-all-compositor-stages-before-draw']
if options.offline:
    loopback = ', EXCLUDE 127.0.0.1' if options.http else ''
    flags.append(f'--host-resolver-rules=MAP * ~NOTFOUND{loopback}')

profile = tempfile.mkdtemp(prefix='chrome_capture.')
proc = subprocess.Popen(
    ['env', '-u', 'DISPLAY', options.chrome, *flags,
     '--user-data-dir=' + profile, '--remote-debugging-port=0',
     f'--window-size={options.width},{options.height}', 'about:blank'],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


class Connection:
    """The DevTools protocol over one websocket, without dependencies."""

    def __init__(self, port, path):
        self.sock = socket.create_connection(('127.0.0.1', port))
        self.sock.settimeout(60)
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall((f'GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n'
                           'Upgrade: websocket\r\nConnection: Upgrade\r\n'
                           f'Sec-WebSocket-Key: {key}\r\n'
                           'Sec-WebSocket-Version: 13\r\n\r\n').encode())
        buffer = b''
        while b'\r\n\r\n' not in buffer:
            buffer += self.sock.recv(4096)
        self.buffer = buffer.split(b'\r\n\r\n', 1)[1]
        self.counter = 0
        self.events = []

    def send(self, message):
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
        self.sock.sendall(bytes(header) +
                          bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def take(self, count):
        while len(self.buffer) < count:
            chunk = self.sock.recv(1 << 20)
            if not chunk:
                raise ConnectionError('Chrome closed the connection')
            self.buffer += chunk
        head, self.buffer = self.buffer[:count], self.buffer[count:]
        return head

    def receive(self):
        message = b''
        while True:
            first, second = self.take(2)
            size = second & 0x7f
            if size == 126:
                size = struct.unpack('>H', self.take(2))[0]
            elif size == 127:
                size = struct.unpack('>Q', self.take(8))[0]
            message += self.take(size)
            if first & 0x80:
                return json.loads(message.decode())

    def call(self, method, params=None, timeout=60):
        """Sends a command and returns its answer, or None past [timeout]."""
        self.counter += 1
        wanted = self.counter
        self.send({'id': wanted, 'method': method, 'params': params or {}})
        deadline = time.time() + timeout
        while time.time() < deadline:
            self.sock.settimeout(max(0.05, deadline - time.time()))
            try:
                message = self.receive()
            except socket.timeout:
                break
            if message.get('id') == wanted:
                return message
            if 'method' in message:
                self.events.append(message['method'])
        return None

    def wait_for(self, event, timeout):
        deadline = time.time() + timeout
        while event not in self.events and time.time() < deadline:
            self.sock.settimeout(max(0.05, deadline - time.time()))
            try:
                message = self.receive()
            except socket.timeout:
                break
            if 'method' in message:
                self.events.append(message['method'])
        found = event in self.events
        if found:
            self.events.remove(event)
        return found


def connect():
    port_file = os.path.join(profile, 'DevToolsActivePort')
    for _ in range(200):
        if os.path.exists(port_file) and open(port_file).read().strip():
            break
        time.sleep(0.1)
    port = int(open(port_file).read().split()[0])
    for _ in range(100):
        try:
            listed = json.load(urllib.request.urlopen(f'http://127.0.0.1:{port}/json'))
            pages = [entry for entry in listed if entry['type'] == 'page']
            if pages:
                return Connection(port, pages[0]['webSocketDebuggerUrl'].split(f':{port}')[1])
        except OSError:
            pass
        time.sleep(0.2)
    sys.exit('Chrome gave no page to drive')


def run_in_frames(chrome):
    """Moves the page's clock frame by frame; False when it fell back to
    real time."""
    started = time.time()
    next_frame = 'new Promise(done => requestAnimationFrame(() => done(1)))'
    for _ in range(options.budget // frame_ms):
        chrome.call('Emulation.setVirtualTimePolicy',
                    {'policy': 'pauseIfNetworkFetchesPending', 'budget': frame_ms})
        expired = chrome.wait_for('Emulation.virtualTimeBudgetExpired', step_timeout)
        drawn = expired and chrome.call(
            'Runtime.evaluate',
            {'expression': next_frame, 'awaitPromise': True, 'returnByValue': True},
            timeout=step_timeout) is not None
        if not drawn or time.time() - started > wall_limit:
            chrome.call('Emulation.setVirtualTimePolicy', {'policy': 'advance'})
            time.sleep(1)
            return False
    return True


try:
    chrome = connect()
    chrome.call('Page.enable')
    # The window's size holds the browser's own frame too: the page is
    # given exactly the viewport, as the engine is.
    chrome.call('Emulation.setDeviceMetricsOverride',
                {'width': options.width, 'height': options.height,
                 'deviceScaleFactor': 1, 'mobile': False})
    # Time stands still from before the page starts, so the whole budget
    # is the page's.
    chrome.call('Emulation.setVirtualTimePolicy', {'policy': 'pause'})
    chrome.call('Page.navigate', {'url': url})
    in_frames = run_in_frames(chrome)
    note = '' if in_frames else ' (ran on real time: a frame or fetch never ended)'
    if options.collect and options.json:
        collect = open(options.collect, encoding='utf-8').read()
        result = chrome.call('Runtime.evaluate',
                             {'expression': collect, 'returnByValue': True}) or {}
        value = result.get('result', {}).get('result', {}).get('value')
        if not value:
            sys.exit(f'Chrome gave no geometry for {options.site}: {json.dumps(result)[:400]}')
        with open(options.json, 'w', encoding='utf-8') as f:
            f.write(value)
        print(f'chrome geometry of {options.site}{note}')
    if options.png:
        shot = chrome.call('Page.captureScreenshot', {'format': 'png'}) or {}
        data = shot.get('result', {}).get('data')
        if not data:
            sys.exit(f'Chrome gave no screenshot for {options.site}: {json.dumps(shot)[:400]}')
        with open(options.png, 'wb') as f:
            f.write(base64.b64decode(data))
        print(f'chrome screenshot of {options.site}{note}')
finally:
    proc.terminate()
    try:
        proc.wait(10)
    except subprocess.TimeoutExpired:
        proc.kill()
    shutil.rmtree(profile, ignore_errors=True)
    if server:
        server.shutdown()
