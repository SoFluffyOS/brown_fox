import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// `scrollIntoView` scrolls each scroll container around the element, the
/// innermost first, aligning the element along the container's block and
/// inline axes as that container writes them. Expected values are headless
/// Chrome's (probe t990).
void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_into_view');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  /// What the script [script] logs last, run after a page holding [body].
  List<Object?> run(String body, String script) {
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<!doctype html><body style="margin:0">$body<script>$script</script>'
      '</body>',
    );
    preview.document.pump(800, 600);
    return switch (jsonDecode(host.consoleLines.last)) {
      final List<Object?> values => values,
      _ => const [],
    };
  }

  /// `[scrollLeft, scrollTop]` of a 100x60 scroller of [mode] over a
  /// 300x200 box after its 20x20 target at (150, 120) is scrolled into view
  /// with [options].
  List<Object?> read(String mode, String options) => run(
    '<div id="s" style="width:100px;height:60px;overflow:auto;$mode">'
        '<div style="width:300px;height:200px;position:relative">'
        '<div id="t" style="position:absolute;left:150px;top:120px;'
        'width:20px;height:20px"></div></div></div>',
    'var s = document.getElementById("s");'
        'document.getElementById("t").scrollIntoView($options);'
        'console.log(JSON.stringify([s.scrollLeft, s.scrollTop]));',
  );

  test('a ltr scroller brings the box to its block start, inline nearest', () {
    expect(read('', ''), [70, 120]);
    expect(read('', '{block: "end", inline: "end"}'), [70, 80]);
    expect(read('', '{block: "center", inline: "center"}'), [110, 100]);
    expect(read('', '{block: "nearest", inline: "start"}'), [150, 80]);
  });

  test('an rtl scroller starts its inline axis at the right', () {
    expect(read('direction:rtl', ''), [-50, 120]);
    expect(read('direction:rtl', '{block: "nearest", inline: "start"}'), [
      -130,
      80,
    ]);
  });

  test('a vertical-rl scroller starts its block axis at the right', () {
    expect(read('writing-mode:vertical-rl', ''), [-130, 80]);
    expect(read('writing-mode:vertical-rl', '{block: "end", inline: "end"}'), [
      -50,
      80,
    ]);
    expect(read('writing-mode:vertical-lr', ''), [150, 80]);
  });

  test('vertical-rl rtl lines start at the bottom', () {
    const mode = 'writing-mode:vertical-rl;direction:rtl';
    expect(read(mode, ''), [-130, -20]);
    expect(read(mode, '{block: "nearest", inline: "start"}'), [-50, -60]);
  });

  test('nested scrollers scroll inside out', () {
    final values = run(
      '<div id="f" style="width:150px;height:100px;overflow:auto;'
          'direction:rtl"><div id="g" style="width:250px;height:150px;'
          'overflow:auto;direction:ltr;margin-bottom:4px">'
          '<div style="width:300px;height:200px;position:relative">'
          '<div id="t" style="position:absolute;left:150px;top:120px;'
          'width:20px;height:20px"></div></div></div></div>',
      'var f = document.getElementById("f"), g = document.getElementById("g");'
          'document.getElementById("t").scrollIntoView();'
          'console.log(JSON.stringify([f.scrollLeft, f.scrollTop, '
          'g.scrollLeft, g.scrollTop]));',
    );
    expect(values, [0, 54, 0, 50]);
  });
}
