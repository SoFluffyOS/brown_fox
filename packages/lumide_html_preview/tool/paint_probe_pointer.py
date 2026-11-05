#!/usr/bin/env python3 -I
"""Takes headless Chrome's screenshot of a paint probe page with the mouse
over a point of it, or pressed there, for tool/paint_probe.sh.

    paint_probe_pointer.py CHROME PAGE WIDTH HEIGHT SCALE ACTION X Y OUT_PNG

ACTION is `hover` (the mouse moved to X, Y) or `press` (moved there and its
left button held down), X and Y in CSS pixels of the viewport. The page is
given the viewport WIDTH by HEIGHT at device scale SCALE, as the engine is,
and shot two frames after the mouse came.
"""
import base64
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request

chrome_path, page, width, height, scale, action, x, y, out = sys.argv[1:10]
width, height, scale = int(width), int(height), float(scale)
x, y = float(x), float(y)

profile = tempfile.mkdtemp(prefix='paint_probe_pointer.')
proc = subprocess.Popen(
    ['env', '-u', 'DISPLAY', chrome_path, '--headless=new', '--no-sandbox',
     '--disable-gpu', '--hide-scrollbars',
     f'--force-device-scale-factor={scale:g}',
     '--run-all-compositor-stages-before-draw',
     '--user-data-dir=' + profile, '--remote-debugging-port=0',
     f'--window-size={width},{height}', 'about:blank'],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


class Connection:
    """The DevTools protocol over one websocket, without dependencies."""

    def __init__(self, port, path):
        self.sock = socket.create_connection(('127.0.0.1', port))
        self.sock.settimeout(30)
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

    def call(self, method, params=None):
        self.counter += 1
        wanted = self.counter
        self.send({'id': wanted, 'method': method, 'params': params or {}})
        deadline = time.time() + 30
        while time.time() < deadline:
            message = self.receive()
            if message.get('id') == wanted:
                return message
        sys.exit(f'Chrome did not answer {method}')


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


def frames(chrome, count):
    expression = ('new Promise(done => { let left = %d; const next = () => '
                  '--left ? requestAnimationFrame(next) : done(1); '
                  'requestAnimationFrame(next); })' % count)
    chrome.call('Runtime.evaluate',
                {'expression': expression, 'awaitPromise': True})


try:
    chrome = connect()
    chrome.call('Page.enable')
    chrome.call('Emulation.setDeviceMetricsOverride',
                {'width': width, 'height': height,
                 'deviceScaleFactor': scale, 'mobile': False})
    chrome.call('Page.navigate', {'url': 'file://' + os.path.realpath(page)})
    ready = 'new Promise(done => document.readyState === "complete" ? done(1) : addEventListener("load", () => done(1)))'
    chrome.call('Runtime.evaluate', {'expression': ready, 'awaitPromise': True})
    frames(chrome, 2)
    chrome.call('Input.dispatchMouseEvent',
                {'type': 'mouseMoved', 'x': x, 'y': y, 'button': 'none'})
    if action == 'press':
        chrome.call('Input.dispatchMouseEvent',
                    {'type': 'mousePressed', 'x': x, 'y': y, 'button': 'left',
                     'buttons': 1, 'clickCount': 1})
    frames(chrome, 3)
    shot = chrome.call('Page.captureScreenshot', {'format': 'png'})
    data = shot.get('result', {}).get('data')
    if not data:
        sys.exit(f'Chrome gave no screenshot of {page}')
    with open(out, 'wb') as f:
        f.write(base64.b64decode(data))
finally:
    proc.terminate()
    try:
        proc.wait(10)
    except subprocess.TimeoutExpired:
        proc.kill()
    shutil.rmtree(profile, ignore_errors=True)
