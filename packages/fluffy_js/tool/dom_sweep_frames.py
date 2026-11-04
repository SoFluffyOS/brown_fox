#!/usr/bin/env python3 -I
"""Records Chrome's answers to the sweep checks that need frames drawn.

    dom_sweep_frames.py CHROME WORK_DIR PREFIXES OUT_JSON

`--dump-dom` draws no frames, so scroll and view timelines never become
active there. The checks whose names start with one of PREFIXES (separated
by commas) run here instead, in a headless
Chrome driven over the DevTools protocol, which draws frames as a window
does. WORK_DIR holds tests.js (window.__tests, every check) and runner.js;
the answers of those checks are written to OUT_JSON.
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

chrome, work, prefix, out = sys.argv[1:5]

tests_js = open(os.path.join(work, 'tests.js'), encoding='utf-8').read()
start = tests_js.index('[')
tests = json.loads(tests_js[start:tests_js.rindex(']') + 1])
frames = [test for test in tests if test[0].startswith(tuple(prefix.split(',')))]
with open(os.path.join(work, 'frames_tests.js'), 'w', encoding='utf-8') as f:
    f.write('window.__tests = ' + json.dumps(frames) + ';\n')
with open(os.path.join(work, 'frames.html'), 'w', encoding='utf-8') as f:
    f.write('<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>battery'
            '</title></head>\n<body><div id="sandbox"></div><pre id="__out">'
            '</pre>\n<script src="frames_tests.js"></script>\n<script '
            'src="runner.js"></script>\n</body></html>\n')

profile = tempfile.mkdtemp(prefix='dom_sweep_frames.')
proc = subprocess.Popen(
    ['env', '-u', 'DISPLAY', chrome, '--headless=new', '--no-sandbox',
     '--disable-gpu', '--user-data-dir=' + profile, '--remote-debugging-port=0',
     '--window-size=800,600', 'about:blank'],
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

    def call(method, params=None):
        counter[0] += 1
        send({'id': counter[0], 'method': method, 'params': params or {}})
        while True:
            message = receive()
            if message.get('id') == counter[0]:
                return message

    def evaluate(expression):
        result = call('Runtime.evaluate', {'expression': expression,
                                           'returnByValue': True})
        return result.get('result', {}).get('result', {}).get('value')

    call('Page.enable')
    call('Runtime.enable')
    call('Page.navigate', {'url': 'file://' + os.path.join(work, 'frames.html')})
    for _ in range(100):
        if evaluate('document.readyState') == 'complete':
            break
        time.sleep(0.1)
    evaluate('window.__runAll(window.__tests)')
    deadline = time.time() + 120
    while time.time() < deadline and not evaluate('window.__done === true'):
        time.sleep(0.2)
    results = json.loads(evaluate('JSON.stringify(window.__results)') or '{}')
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(results, f)
    print(f'{len(results)} answers with frames drawn')
finally:
    proc.terminate()
    try:
        proc.wait(10)
    except subprocess.TimeoutExpired:
        proc.kill()
    shutil.rmtree(profile, ignore_errors=True)
