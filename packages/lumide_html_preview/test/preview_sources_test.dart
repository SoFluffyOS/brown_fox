import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('sources'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('a file read again unchanged gives the same text, and a changed or '
      'missing one is read as it is now', () {
    final path = p.join(directory.path, 'site.css');
    final file = File(path)..writeAsStringSync('p { color: red }');
    final sources = FileSystemSources();
    final first = sources.readText(path);
    expect(first, 'p { color: red }');
    expect(identical(sources.readText(path), first), isTrue);
    file.writeAsStringSync('p { color: blue; margin: 0 }');
    expect(sources.readText(path), 'p { color: blue; margin: 0 }');
    sources.buffers[path] = 'unsaved';
    expect(sources.readText(path), 'unsaved');
    sources.buffers.remove(path);
    file.deleteSync();
    expect(sources.readText(path), isNull);
    expect(sources.readText(directory.path), isNull);
  });
}
