import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A sheet a script adds or changes is read again with every other sheet,
/// and only the boxes whose style it moves are laid out again.
void main() {
  final paragraphs = [
    for (var index = 0; index < 200; index++)
      '<p id="p$index" style="margin:0">paragraph $index</p>',
  ].join();
  const late = '#p5 { padding-top: 10px }';

  test('a sheet read again keeps the layout of the boxes it does not '
      'restyle', () {
    final document = layoutHtml(paragraphs);
    final before = document.layout.blocksLaidOut;
    document.extraSheets.add(late);
    document.reloadStyles();
    document.pump(400, 600);
    expect(document.layout.blocksLaidOut - before, lessThan(10));
    final fresh = layoutHtml(paragraphs, css: late);
    for (final id in ['p4', 'p5', 'p6', 'p199']) {
      expect(document.rect(id), fresh.rect(id), reason: id);
    }
  });

  test('a sheet read again that restyles every box lays them out again', () {
    const every = 'p { padding-top: 3px }';
    final document = layoutHtml(paragraphs);
    document.extraSheets.add(every);
    document.reloadStyles();
    document.pump(400, 600);
    final fresh = layoutHtml(paragraphs, css: every);
    for (final id in ['p0', 'p5', 'p199']) {
      expect(document.rect(id), fresh.rect(id), reason: id);
    }
  });
}
