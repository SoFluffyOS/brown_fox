import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// A box that is no scroll container, `overflow: clip` or `visible`, does
/// not scroll when a script sets `scrollTop` or `scrollLeft`, nor does a
/// scroller along an axis that is `clip`; its `scrollWidth` and
/// `scrollHeight` are its client size grown to the scrollable overflow of
/// what it holds, measured from its padding box. Expected values are
/// headless Chrome's (probes t942, t961).
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_unscrolled');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// `[scrollWidth, scrollHeight, scrollLeft, scrollTop, child top]` of
  /// `#b` after a script asks it to scroll 50px both ways.
  List<Object?> read(String box, String child) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0"><div id="b" style="width:100px;'
      'height:60px;$box"><div id="c" style="width:200px;height:100px;$child">'
      '</div></div><script>var b = document.getElementById("b");'
      'var w = b.scrollWidth, h = b.scrollHeight;'
      'b.scrollLeft = 50; b.scrollTop = 50;'
      'console.log(JSON.stringify([w, h, b.scrollLeft, b.scrollTop, '
      'document.getElementById("c").getBoundingClientRect().top]));'
      '</script></body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  test('clip and visible boxes are not scrolled by script', () {
    expect(read('overflow:clip', ''), [200, 100, 0, 0, 0]);
    expect(read('overflow:visible', ''), [200, 100, 0, 0, 0]);
    expect(read('overflow:clip;overflow-clip-margin:20px', ''), [
      200,
      100,
      0,
      0,
      0,
    ]);
  });

  test('a clip axis of a scroller is not scrolled either', () {
    expect(read('overflow-x:clip;overflow-y:auto', ''), [200, 100, 0, 40, -40]);
    expect(read('overflow-x:hidden;overflow-y:visible', ''), [
      200,
      100,
      50,
      40,
      -40,
    ]);
  });

  test('their scroll size reaches what they hold from the padding box', () {
    expect(read('padding:10px 20px', '').take(2), [220, 110]);
    expect(read('border:5px solid', '').take(2), [200, 100]);
    expect(read('', 'transform:translate(30px,20px)').take(2), [230, 120]);
    expect(read('', 'margin:-20px 0 0 -30px').take(2), [170, 100]);
    expect(
      read(
        'overflow:clip;position:relative',
        'position:absolute;left:50px;'
            'top:30px',
      ).take(2),
      [250, 130],
    );
    expect(read('padding:10px', 'width:50px;height:20px').take(2), [120, 80]);
  });
}
