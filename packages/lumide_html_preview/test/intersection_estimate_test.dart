import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_observe');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  PreviewSession session() => PreviewSession(
    sources: FileSystemSources(),
    host: host,
    entryPath: p.join(directory.path, 'index.html'),
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );

  // Every paragraph holds a picture the page watches, as lazy loaders do.
  final page =
      '<body style="margin:0">${[for (var index = 0; index < 400; index++) '<p>row $index with words <span class="pic" id="i$index" style="display:inline-block;width:20px;height:20px"></span></p>'].join()}'
      '<script>var seen = [];'
      'var io = new IntersectionObserver(function (entries) {'
      'entries.forEach(function (e) { if (e.isIntersecting) seen.push(e.target.id); });'
      '}, { rootMargin: "100px" });'
      'document.querySelectorAll(".pic").forEach(function (e) { io.observe(e); });'
      '</script>';

  List<String> seen(PreviewSession preview) {
    final lines = <String>[];
    final runtime = preview.runtime;
    if (runtime == null) return lines;
    final previous = runtime.onConsole;
    runtime
      ..onConsole = ((level, text) => lines.add(text))
      ..runScript('console.log(seen.join(","));')
      ..onConsole = previous;
    return lines.single.split(',').where((id) => id.isNotEmpty).toList();
  }

  test('watching every picture does not lay the page out', () {
    final preview = session()..reload(page);
    final document = preview.document;
    preview.runtime?.tick(const Duration(milliseconds: 16));
    expect(document.layout.deferral.isComplete, isFalse);
    expect(document.fullReads, 0);
    final far = document.arena.flatParent(document.byId('i390'));
    expect(document.layout.deferral.isDeferred(far), isTrue);
    final shown = seen(preview);
    expect(shown, contains('i0'));
    expect(shown, isNot(contains('i300')));
    preview.dispose();
  });

  test('estimates answer as the exact layout does while scrolling', () {
    final preview = session()..reload(page);
    final exact = session()..reload(page);
    exact.document.layout.deferral.enabled = false;
    for (var top = 0.0; top < 9000; top += 700) {
      for (final each in [preview, exact]) {
        each.controller.updateExtent(
          each.document.layout.documentHeight,
          each.controller.viewportHeight,
        );
        each.runtime?.runScript('window.scrollTo(0, $top);');
        each.runtime?.tick(Duration(milliseconds: 16 + top.round()));
      }
      expect(seen(preview), seen(exact), reason: 'at $top');
    }
    expect(preview.document.layout.deferral.isComplete, isFalse);
    preview.dispose();
    exact.dispose();
  });
}
