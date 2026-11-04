import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _page = 'https://site.example/index.html';

final class _Files implements RemoteFetcher {
  _Files(this.files);

  final Map<String, String> files;

  /// Every address asked for, in order.
  final List<String> requested = [];

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    final text = files[address];
    return RemoteResponse(
      status: switch (text) {
        null => 404,
        _ => 200,
      },
      bytes: Uint8List.fromList(utf8.encode(text ?? '')),
      url: address,
      // A module is refused unless it is sent as JavaScript, as in Chrome.
      headers: switch (address.endsWith('.js')) {
        true => const {'content-type': 'text/javascript'},
        false => const {},
      },
    );
  }
}

/// A script past the size that is compiled on the worker, logging [label]
/// once it ran; its loops end on their own.
String _large(String label) {
  final functions = [
    for (var index = 0; index < 400; index++)
      'function f${label}_$index(x) { var t = 0; '
          'for (var i = 0; i < 3; i++) { t += x + i; } return t; }',
  ].join('\n');
  return '$functions\nconsole.log("$label " + f${label}_7(1));';
}

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 400 && !done(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late ScriptCompileWorker worker;
  late RecordingPreviewHost host;
  late PreviewSession session;

  setUp(() async {
    worker = await ScriptCompileWorker.spawn();
    host = RecordingPreviewHost();
  });

  tearDown(() {
    session.dispose();
    worker.close();
  });

  late _Files fetcher;

  PreviewSession open(Map<String, String> files) => PreviewSession(
    sources: FileSystemSources(),
    host: host,
    entryPath: _page,
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    remote: fetcher = _Files(files),
    loader: TurboPageLoader(compileWorker: worker),
  );

  test('a large script is compiled on the worker and runs in its place among '
      'the page scripts', () async {
    final big = _large('big');
    expect(ScriptCompileWorker.shouldCompile(utf8.encode(big).length), isTrue);
    session =
        open({
          'https://site.example/big.js': big,
          'https://site.example/small.js': 'console.log("small");',
        })..reload(
          '<script src="/big.js"></script><script>console.log("inline");'
          '</script><script src="/small.js"></script>',
          entryPath: _page,
        );
    await _until(() => host.consoleLines.length == 3);
    expect(host.consoleLines, ['big 6', 'inline', 'small']);
    final key = CodeKey.of(big, CodeMode.script, defaultLazyBodyThreshold);
    expect(MemoryCodeCache.shared.lookup(key)?.source, big);
  });

  test('a small script goes to the worker while it is idle, and one whose '
      'code is had already is not sent to it', () async {
    final small = [
      for (var index = 0; index < 40; index++)
        'function s$index(x) { return x + $index; }',
      'console.log("small " + s3(1));',
    ].join('\n');
    final length = utf8.encode(small).length;
    expect(length, greaterThan(ScriptCompileWorker.idleLength));
    expect(length, lessThan(ScriptCompileWorker.minimumLength));
    MemoryCodeCache.shared.clear();
    final files = {'https://site.example/small.js': small};
    const html = '<script src="/small.js"></script>';
    session = open(files)..reload(html, entryPath: _page);
    await _until(() => host.consoleLines.isNotEmpty);
    expect(host.consoleLines, ['small 4']);
    expect(worker.compiled, 1);
    session.dispose();
    session = open(files)..reload(html, entryPath: _page);
    await _until(() => host.consoleLines.length == 2);
    expect(host.consoleLines, ['small 4', 'small 4']);
    expect(worker.requested, 1);
    expect(worker.compiled, 1);
  });

  test('a large script whose code is had here runs at once, without the '
      'worker', () async {
    final big = _large('again');
    final files = {'https://site.example/again.js': big};
    const html = '<script src="/again.js" defer></script>';
    session = open(files)..reload(html, entryPath: _page);
    await _until(() => host.consoleLines.isNotEmpty);
    expect(worker.requested, 1);
    session.dispose();
    session = open(files)..reload(html, entryPath: _page);
    await _until(() => host.consoleLines.length == 2);
    expect(host.consoleLines, ['again 6', 'again 6']);
    expect(worker.requested, 1);
    expect(worker.pendingCount, 0);
  });

  test('a large module is compiled on the worker as a module', () async {
    final body = _large('mod');
    session =
        open({
          'https://site.example/main.js':
              'import { value } from "./dep.js"; console.log("main " + value);',
          'https://site.example/dep.js': '$body\nexport const value = 42;',
        })..reload(
          '<script type="module" src="/main.js"></script>',
          entryPath: _page,
        );
    await _until(() => host.consoleLines.length == 2);
    expect(host.consoleLines, ['mod 6', 'main 42']);
  });

  test('a large module the page names is compiled as a module as soon as it '
      'arrives, and a script as a script', () async {
    final module = '${_large('early')}\nexport const ready = 1;';
    final classic = _large('plain');
    session =
        open({
          'https://site.example/early.js': module,
          'https://site.example/plain.js': classic,
        })..reload(
          '<link rel="modulepreload" href="/early.js">'
          '<script src="/plain.js"></script>'
          '<script type="module">import { ready } from "/early.js"; '
          'console.log("ready " + ready);</script>',
          entryPath: _page,
        );
    await _until(() => host.consoleLines.length == 3);
    expect(host.consoleLines, ['plain 6', 'early 6', 'ready 1']);
  });

  test('a large script that does not compile reports its error', () async {
    session =
        open({
          'https://site.example/bad.js': '${_large('bad')}\nfunction (',
        })..reload(
          '<script src="/bad.js"></script><script>console.log("after");'
          '</script>',
          entryPath: _page,
        );
    await _until(() => host.consoleLines.contains('after'));
    expect(host.consoleLines, [startsWith('SyntaxError'), 'after']);
  });

  test('a classic script marked nomodule is neither fetched nor compiled, '
      'nor one of a type that does not run', () async {
    session =
        open({
          'https://site.example/poly.js': _large('poly'),
          'https://site.example/data.js': _large('data'),
          'https://site.example/app.js': _large('app'),
        })..reload(
          '<script nomodule src="/poly.js" defer></script>'
          '<script type="text/x-template" src="/data.js"></script>'
          '<script src="/app.js" defer></script>',
          entryPath: _page,
        );
    await _until(() => host.consoleLines.isNotEmpty);
    expect(host.consoleLines, ['app 6']);
    expect(
      fetcher.requested.where((address) => address.endsWith('.js')),
      ['https://site.example/app.js'],
    );
    expect(worker.compiled, 1);
  });
}
