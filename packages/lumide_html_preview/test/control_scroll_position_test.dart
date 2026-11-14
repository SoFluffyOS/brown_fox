import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// A text field or a textarea keeps the scroll position script gives it,
/// as far as its text reaches past its client box, as Chrome does (probe
/// t1102): a long value scrolls across, a textarea's lines down. Ahem is
/// 10px a glyph.
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_control_scroll');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// `[scrollLeft, scrollTop]` of `#e` in [body] after [script] ran.
  List<Object?> read(String body, String script) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0;font:10px/10px Ahem">'
      '<style>input, textarea { font: 10px/10px Ahem }</style>'
      '<div style="width:400px">$body</div><script>'
      'var e = document.getElementById("e"); $script'
      'console.log(JSON.stringify([e.scrollLeft, e.scrollTop]));'
      '</script></body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  const field = 'width:100px;height:10px;padding:2px 5px;border:3px solid';

  test('a text field scrolls across as far as its value reaches', () {
    // 20 glyphs of 10px in a 100px editor: 100px to scroll.
    const input = '<input id="e" style="$field" value="aaaaaaaaaaaaaaaaaaaa">';
    expect(read(input, 'e.scrollLeft = 1000; e.scrollTop = 50;'), [100, 0]);
    expect(read(input, 'e.scrollLeft = 30;'), [30, 0]);
  });

  test('a textarea scrolls down as far as its lines reach', () {
    // Five 10px lines in 20px of content: 30px to scroll.
    const area =
        '<textarea id="e" style="width:100px;height:20px;padding:2px;'
        'border:1px solid">1\n2\n3\n4\n5</textarea>';
    expect(read(area, 'e.scrollTop = 1000;'), [0, 30]);
    expect(read(area, 'e.scrollTop = 7;'), [0, 7]);
  });

  test('a field whose value fits does not scroll', () {
    expect(
      read('<input id="e" style="$field" value="a">', 'e.scrollLeft = 50;'),
      [0, 0],
    );
  });
}
