import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// An element that makes no box of its own, a non-replaced inline or one
/// shown with `display: contents`, has a `scrollWidth` and `scrollHeight`
/// of 0, as in Chrome, whatever its lines cover; a replaced inline keeps
/// its box's (probe t1061).
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_inline_scroll');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// `[scrollWidth, scrollHeight]` of `#e` in [body].
  List<Object?> read(String body) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:100px">$body</div><script>'
      'var e = document.getElementById("e");'
      'console.log(JSON.stringify([e.scrollWidth, e.scrollHeight]));'
      '</script></body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  test('a non-replaced inline has no scroll size', () {
    expect(read('<span id="e">some text</span>'), [0, 0]);
    expect(
      read('<span id="e" style="padding:0 10px;border:2px solid">x</span>'),
      [0, 0],
    );
    expect(read('<a id="e" href="#">link <b>bold</b></a>'), [0, 0]);
    expect(read('<span id="e">a span that wraps over lines</span>'), [0, 0]);
    expect(
      read('<span id="e"><div style="width:400px;height:10px"></div></span>'),
      [0, 0],
    );
    expect(read('<span id="e" style="display:contents">text</span>'), [0, 0]);
  });

  test('a box keeps its scroll size', () {
    expect(read('<span id="e" style="display:inline-block">ab</span>'), [
      20,
      10,
    ]);
    expect(read('<img id="e" style="width:40px;height:30px">'), [40, 30]);
  });
}
