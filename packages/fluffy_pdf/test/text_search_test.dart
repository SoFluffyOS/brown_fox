import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:fluffy_pdf/src/text/text_search.dart';
import 'package:flutter_test/flutter_test.dart';

/// Letters of 10 by 10 points, with 10 points between the lines.
PageText _page(String text) {
  final boxes = Float32List(text.length * 4);
  var x = 0.0;
  var y = 0.0;
  for (var i = 0; i < text.length; i++) {
    boxes.setAll(i * 4, [x, y, x + 10, y + 10]);
    x += 10;
    if (text[i] != '\n') continue;
    x = 0;
    y += 20;
  }
  return (text: text, boxes: boxes);
}

void main() {
  test('finds text whatever its case, line breaks and quotes', () {
    expect(TextSearch('HELLO world').matches('Say hello\nWorld'), [4, 15]);
    expect(TextSearch("don't").matches('I don\u2019t'), [2, 7]);
    expect(TextSearch('aa').matches('aaaa'), [0, 2, 2, 4]);
    expect(TextSearch('  ').matches('a  b'), isEmpty);
    // This letter becomes two in lower case, which must not move the rest.
    expect(TextSearch('b').matches('\u0130b'), [1, 2]);
  });

  test('can tell cases and whole words apart', () {
    expect(TextSearch('Art', matchesCase: true).matches('art Art'), [4, 7]);
    expect(TextSearch('art', isWholeWord: true).matches('party art'), [6, 9]);
  });

  test('finds letters, words and places', () {
    final page = _page('one two\nthree');
    expect(page.letterAt(45, 5), 4);
    expect(page.letterAt(45, 15), -1);
    expect(page.letterAt(45, 12, slack: 3), 4);
    expect(page.wordAt(5), (4, 7));
    expect(page.wordAt(3), (3, 4));
    expect(page.placeAt(2, 5), 0);
    expect(page.placeAt(8, 5), 1);
    // Beside a line is its end, not the line below.
    expect(page.placeAt(200, 8), 7);
    expect(page.placeAt(-20, 25), 8);
  });

  test('a finger between two lines gets the closer one', () {
    // Both lines are within reach of a finger, wherever it is.
    final page = _page('one two\nthree');
    expect(page.letterAt(5, 5, slack: 12), 0);
    expect(page.letterAt(5, 14, slack: 12), 0);
    expect(page.letterAt(5, 16, slack: 12), 8);
    expect(page.letterAt(15, 25, slack: 12), 9);
    expect(page.letterAt(5, 50, slack: 12), -1);
    // Tall letters reach into the next line.
    final tight = (
      text: 'a\nb',
      boxes: Float32List.fromList([0, 0, 10, 14, 0, 0, 0, 0, 0, 10, 10, 24]),
    );
    expect(tight.letterAt(5, 11), 0);
    expect(tight.letterAt(5, 13), 2);
  });

  test('gives one box for each line', () {
    expect(_page('one two\nthree').boxesOf(4, 10), [
      40, 0, 70, 10, //
      0, 20, 20, 30, //
    ]);
  });
}
