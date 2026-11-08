import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A list inside another list, a definition list among them, has no margin
// above or below, as Chrome's user-agent sheet gives every pairing of dir,
// dl, menu, ol and ul: w3.org's specs put a <ul> in the <dd> of a <dl>, and
// each stood 16px lower than in Chrome, moving the rest of the page.
void main() {
  double topOf(String html, String id) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">$html',
    );
    return doc.boxOf(id).y - doc.boxOf('first').y;
  }

  test('a list in a definition stands right under its term', () {
    expect(
      topOf(
        '<dl id="first"><dt>term</dt><dd><ul id="u"><li>a</li></ul></dd>'
            '</dl>',
        'u',
      ),
      10,
    );
  });

  test('a definition list in a list item has no margin either', () {
    expect(
      topOf('<ul id="first"><li>a<dl id="d"><dt>t</dt></dl></li></ul>', 'd'),
      10,
    );
  });

  test('a list in a menu has no margin either', () {
    expect(
      topOf(
        '<menu id="first"><li>a<ol id="o"><li>b</li></ol></li></menu>',
        'o',
      ),
      10,
    );
  });

  test('a list on its own keeps its margin', () {
    expect(topOf('<p id="first">x</p><ul id="u"><li>a</li></ul>', 'u'), 20);
  });
}
