// Shoots a saved page in headless Chrome as the shot tool's scroll mode does
// in the engine: scrolled to the bottom a screen at a time, then the whole
// page. Writes chrome_bottom.png and chrome_full.png beside the page.
//   dart run tool/chrome_full.dart SITE_DIR [WIDTH] [HEIGHT] [CAP]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: chrome_full.dart SITE_DIR [WIDTH] [HEIGHT] [CAP]');
    exitCode = 2;
    return;
  }
  int at(int index, int fallback) => switch (index < args.length) {
    true => int.parse(args[index]),
    false => fallback,
  };
  final dir = Directory(args[0]).absolute.path;
  final width = at(1, 1280);
  final height = at(2, 800);
  final cap = at(3, 16000);
  final profile = Directory.systemTemp.createTempSync('chrome-full');
  final chrome = await Process.start('google-chrome', [
    '--headless=new',
    '--disable-gpu',
    '--no-sandbox',
    '--hide-scrollbars',
    '--force-device-scale-factor=1',
    '--remote-debugging-port=0',
    '--user-data-dir=${profile.path}',
    '--window-size=$width,$height',
    '--no-first-run',
    '--no-default-browser-check',
    'about:blank',
  ]);
  final found = Completer<String>();
  final listening = RegExp(r'DevTools listening on ws://([^/]+)/');
  chrome.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      final match = listening.firstMatch(line);
      if (match == null || found.isCompleted) return;
      found.complete(match.group(1));
    },
  );
  unawaited(chrome.stdout.drain<void>());
  try {
    final host = await found.future.timeout(const Duration(seconds: 20));
    final page = await _Page.open(host);
    await page.shoot(dir, width, height, cap);
    await page.close();
  } finally {
    chrome.kill(ProcessSignal.sigkill);
    await chrome.exitCode;
    try {
      profile.deleteSync(recursive: true);
    } on FileSystemException {
      // A helper still holds a file; the temp directory is cleaned later.
    }
  }
}

/// One DevTools page session.
final class _Page {
  _Page(this._socket, this._client) {
    _socket.listen((data) {
      final message = jsonDecode(data as String) as Map<String, Object?>;
      if (message['id'] case final int id) {
        _pending.remove(id)?.complete(message);
        return;
      }
      _events.add(message);
    });
  }

  static Future<_Page> open(String host) async {
    final client = HttpClient();
    final request = await client.getUrl(Uri.parse('http://$host/json/list'));
    final body = await (await request.close()).transform(utf8.decoder).join();
    final targets = (jsonDecode(body) as List).cast<Map<String, Object?>>();
    final target = targets.firstWhere((each) => each['type'] == 'page');
    final socket = await WebSocket.connect(
      '${target['webSocketDebuggerUrl']}',
    );
    return _Page(socket, client);
  }

  final WebSocket _socket;
  final HttpClient _client;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  final StreamController<Map<String, Object?>> _events =
      StreamController.broadcast();
  var _id = 0;

  Future<Map<String, Object?>> send(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    final reply = Completer<Map<String, Object?>>();
    _pending[++_id] = reply;
    _socket.add(jsonEncode({'id': _id, 'method': method, 'params': params}));
    return reply.future.timeout(const Duration(seconds: 60));
  }

  Future<Object?> eval(String expression) async {
    final reply = await send('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
      'awaitPromise': true,
    });
    final result = reply['result'];
    if (result is! Map) return null;
    final value = result['result'];
    if (value is! Map) return null;
    return value['value'];
  }

  Future<void> png(String path, Map<String, Object?> params) async {
    final reply = await send('Page.captureScreenshot', {
      'format': 'png',
      ...params,
    });
    final result = reply['result'];
    if (result is! Map) return;
    File(path).writeAsBytesSync(base64Decode('${result['data']}'));
  }

  Future<int> _scrollHeight() async => switch (await eval(
    'document.scrollingElement.scrollHeight',
  )) {
    final num value => value.toInt(),
    _ => 0,
  };

  Future<void> shoot(String dir, int width, int height, int cap) async {
    await send('Page.enable');
    // The window's own frame would take room from the viewport otherwise.
    await send('Emulation.setDeviceMetricsOverride', {
      'width': width,
      'height': height,
      'deviceScaleFactor': 1,
      'mobile': false,
    });
    final loaded = _events.stream.firstWhere(
      (event) => event['method'] == 'Page.loadEventFired',
    );
    await send('Page.navigate', {
      'url': Uri.file('$dir/index.html').toString(),
    });
    await loaded.timeout(const Duration(seconds: 30), onTimeout: () => {});
    await Future<void>.delayed(const Duration(seconds: 4));
    // A screen at a time, as a reader scrolls, so lazy content comes in.
    final total = await _scrollHeight();
    for (var y = 0; y < total; y += height) {
      await eval('scrollTo(0, $y)');
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    await eval('scrollTo(0, 1e9)');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final bottom = await eval('scrollY');
    await png('$dir/chrome_bottom.png', const {});
    await eval('scrollTo(0, 0)');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final documentHeight = await _scrollHeight();
    await png('$dir/chrome_full.png', {
      'captureBeyondViewport': true,
      'clip': {
        'x': 0,
        'y': 0,
        'width': width,
        'height': math.min(documentHeight, cap),
        'scale': 1,
      },
    });
    stdout.writeln('CHROME docHeight=$documentHeight bottomY=$bottom');
  }

  Future<void> close() async {
    await _socket.close();
    _client.close(force: true);
  }
}
