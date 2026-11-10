import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome wraps after a hyphen between a letter or digit and a digit, as in
// an ISBN or a date, `978-1617290862` or `2013-12-03`, where the text
// engine keeps them together; a minus sign that starts a word still holds
// to its number.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ({double width, double height}) shrunk(String text) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:1px">'
      '<span id="s" style="display:inline-block">$text</span>'
      '</div></body>',
    );
    final box = doc.boxOf('s');
    return (width: box.width, height: box.height);
  }

  test('a line wraps after a hyphen before a digit', () {
    expect(shrunk('978-1617'), (width: 40, height: 20));
    expect(shrunk('ab-1617'), (width: 40, height: 20));
    expect(shrunk('2013-12-03'), (width: 50, height: 20));
    expect(shrunk('(110-111)'), (width: 50, height: 20));
    expect(shrunk('a-1'), (width: 20, height: 20));
  });

  test('a minus sign holds to its number', () {
    expect(shrunk('x -12'), (width: 30, height: 20));
  });

  test('the break holds in text that wraps at its spaces', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:120px">xxxxxx 978-1617 '
      '<span id="e" style="display:inline-block">e</span></div></body>',
    );
    expect(doc.boxOf('e').x, closeTo(50, 0.5));
    expect(doc.boxOf('e').y, 10);
  });
}
