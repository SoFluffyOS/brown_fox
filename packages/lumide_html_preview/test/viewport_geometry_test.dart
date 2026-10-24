import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_viewport');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  PreviewSession session() => PreviewSession(
    sources: FileSystemSources(),
    host: host,
    entryPath: p.join(directory.path, 'index.html'),
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );

  final rows = [
    for (var index = 0; index < 300; index++)
      '<p>row $index with a few words that wrap at some width</p>',
  ];
  final page =
      '<body style="margin:0">${rows.take(150).join()}<div id="late" '
      'style="height:30px"></div>${rows.skip(150).join()}';

  test('a script reads the exact box of an element far down the page', () {
    final preview = session();
    preview.reload(
      '$page<script>var e = document.getElementById("late");'
      'var r = e.getBoundingClientRect();'
      'console.log(r.top, e.offsetTop, r.height);</script>',
    );
    final document = preview.document;
    expect(document.layout.deferral.isComplete, isFalse);
    document.pump(
      document.layout.viewportWidth,
      document.layout.viewportHeight,
    );
    final box = document.layout.borderBoxInDocument(document.byId('late'));
    final top = box.top.round();
    expect(host.consoleLines, ['$top $top 30']);
    preview.dispose();
  });

  test('a sheet a script adds applies to the next geometry read', () {
    final preview = session();
    preview.reload(
      '<body style="margin:0"><div id="box"></div>'
      '<style id="s"></style><script>'
      'var box = document.getElementById("box");'
      'var sheet = document.createElement("style");'
      'sheet.textContent = "#box { height: 40px; width: 30px }";'
      'document.body.appendChild(sheet);'
      'console.log(box.offsetHeight, box.getBoundingClientRect().width,'
      ' getComputedStyle(box).height);'
      'document.getElementById("s").textContent = "#box { height: 70px !important }";'
      'console.log(box.offsetHeight, getComputedStyle(box).height);'
      '</script>',
    );
    expect(host.consoleLines, ['40 30 40px', '70 70px']);
    preview.dispose();
  });

  test('a script scrolls far down a page laid out only at its top', () {
    final preview = session();
    preview.reload(
      '$page<script>window.scrollTo(0, 6000);console.log(window.scrollY);'
      'var r = document.getElementById("late").getBoundingClientRect();'
      'console.log(r.top + window.scrollY);</script>',
    );
    final document = preview.document;
    document.pump(
      document.layout.viewportWidth,
      document.layout.viewportHeight,
    );
    final top = document.layout
        .borderBoxInDocument(document.byId('late'))
        .top
        .round();
    expect(host.consoleLines, ['6000', '$top']);
    preview.dispose();
  });

  test('a script reads the exact height of the whole page', () {
    final preview = session();
    preview.reload(
      '$page<script>console.log(document.documentElement.scrollHeight);'
      '</script>',
    );
    final document = preview.document;
    final height = document.pump(
      document.layout.viewportWidth,
      document.layout.viewportHeight,
    );
    expect(host.consoleLines, ['${height.round()}']);
    preview.dispose();
  });
}
