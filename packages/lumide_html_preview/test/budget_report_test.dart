import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late RecordingPreviewHost host;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_budget');
    host = RecordingPreviewHost();
  });

  tearDown(() => directory.deleteSync(recursive: true));

  PreviewSession session() => PreviewSession(
    sources: FileSystemSources(),
    host: host,
    entryPath: p.join(directory.path, 'index.html'),
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );

  test('a style sheet nested past any real one is reported to the host', () {
    final preview = session();
    const levels = 1000;
    final css = '${'@media screen{' * levels}a{color:red}${'}' * levels}';
    preview.reload('<style>$css</style><p>text</p>');
    preview.document.pump(400, 300);
    final stopped = host.reports.where((line) => line.contains('CSS rule'));
    expect(stopped, isNotEmpty, reason: host.reports.join('\n'));
  });
}
