import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

/// A `<link>` whose sheet a script made and named with an object URL, as the
/// scroll-timeline polyfill does with every sheet it rewrites: Chrome loads
/// it from the blob, so the page keeps its styles.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_blob_sheet');
    File(
      p.join(directory.path, 'base.css'),
    ).writeAsStringSync('#t { width: 10px; height: 10px }');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  PreviewSession open(String script) {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!doctype html><head><link id=l rel=stylesheet href="base.css">'
      '</head><body style="margin:0"><div id=t></div><script>$script'
      '</script></body>',
    );
    session.document.pump(800, 600);
    return session;
  }

  double widthOf(PreviewSession session) {
    final document = session.document;
    return document.layout.width(document.byId('t'));
  }

  test('a link moved to an object URL takes the sheet from the blob', () {
    final session = open(
      "var b = new Blob(['#t { width: 123px; height: 10px }'], "
      "{type: 'text/css'});"
      "document.getElementById('l').setAttribute('href', "
      'URL.createObjectURL(b));',
    );
    expect(widthOf(session), 123);
  });

  test('a link added with an object URL applies its sheet', () {
    final session = open(
      "var b = new Blob(['#t { width: 77px }'], {type: 'text/css'});"
      "var l = document.createElement('link'); l.rel = 'stylesheet';"
      'l.href = URL.createObjectURL(b); document.head.appendChild(l);',
    );
    expect(widthOf(session), 77);
  });
}
