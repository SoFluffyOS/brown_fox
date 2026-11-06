import 'dart:io';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a page loaded again reads its sheets as made the time before', () {
    final directory = Directory.systemTemp.createTempSync('sheet_texts');
    addTearDown(() => directory.deleteSync(recursive: true));
    Directory(p.join(directory.path, 'css')).createSync();
    File(
      p.join(directory.path, 'css', 'site.css'),
    ).writeAsStringSync('p { background: url(dot.png); margin-left: 3px }');
    final entry = p.join(directory.path, 'index.html');
    const page = '<link rel="stylesheet" href="css/site.css"><p id="a">a</p>';
    File(entry).writeAsStringSync(page);
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: entry,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(page);
    final first = session.document;
    expect(first.sheetTextHits, 0);
    session.reload(page);
    final second = session.document;
    expect(identical(first, second), isFalse);
    expect(second.sheetTextHits, greaterThan(0));
    final paragraph = second.byId('a');
    second.pump(400, 300);
    expect(second.styles.styleOf(paragraph).pxOf(Prop.marginLeft), 3);
  });
}
