import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// A scroller scrolls from where its content starts: one that reads from
/// the right, or whose blocks stack from the right, has its scroll origin
/// at the right and a `scrollLeft` that goes negative towards the left, and
/// one whose lines run up has a `scrollTop` that goes negative upwards. Its
/// `scrollWidth` and `scrollHeight` are those of the box as the page sees
/// it, whichever way its content is laid out. Expected values are headless
/// Chrome's (probe t978).
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_mode_scroll');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// `[scrollWidth, scrollHeight, scrollLeft, scrollTop, child left, child
  /// top]` of a 100x60 scroller of [mode] over a 200x100 child, after a
  /// script scrolls it to ([left], [top]); the child's place is from the
  /// scroller's top left.
  List<Object?> read(String mode, int left, int top) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0"><div id="b" style="width:100px;'
      'height:60px;overflow:auto;$mode"><div id="c" style="width:200px;'
      'height:100px"></div></div><script>var b = document.getElementById("b");'
      'var w = b.scrollWidth, h = b.scrollHeight;'
      'b.scrollLeft = $left; b.scrollTop = $top;'
      'var r = document.getElementById("c").getBoundingClientRect();'
      'var q = b.getBoundingClientRect();'
      'console.log(JSON.stringify([w, h, b.scrollLeft, b.scrollTop, '
      'r.left - q.left, r.top - q.top]));'
      '</script></body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  const far = 100000;

  test('an rtl scroller scrolls left from its right edge', () {
    expect(read('direction:rtl', -far, far), [200, 100, -100, 40, 0, -40]);
    expect(read('direction:rtl', far, -far), [200, 100, 0, 0, -100, 0]);
    expect(read('direction:rtl', -30, 20), [200, 100, -30, 20, -70, -20]);
  });

  test('a vertical-rl scroller scrolls left, and down along its lines', () {
    expect(read('writing-mode:vertical-rl', -far, far), [
      200,
      100,
      -100,
      40,
      0,
      -40,
    ]);
    expect(read('writing-mode:vertical-rl', far, -far), [
      200,
      100,
      0,
      0,
      -100,
      0,
    ]);
  });

  test('vertical-lr and sideways-lr scroll right, the latter up', () {
    expect(read('writing-mode:vertical-lr', far, far), [
      200,
      100,
      100,
      40,
      -100,
      -40,
    ]);
    expect(read('writing-mode:sideways-lr', far, -far), [
      200,
      100,
      100,
      -40,
      -100,
      0,
    ]);
  });

  test('a ltr scroller still scrolls from its top left', () {
    expect(read('', far, far), [200, 100, 100, 40, -100, -40]);
  });
}
