import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The text engine reports the whole line as the narrowest a text without a
// space can be, though a line may break inside it after a hyphen between
// words, as in `self-contained`, or at a zero-width space. Chrome's
// min-content width is its widest piece.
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

  test('a hyphen between words ends a piece', () {
    expect(shrunk('aa-bb'), (width: 30, height: 20));
    expect(shrunk('aaa-bb-c'), (width: 40, height: 20));
  });

  test('a zero-width space ends a piece', () {
    expect(shrunk('aaa​bb'), (width: 30, height: 20));
  });

  test('marks no line breaks at keep the text whole', () {
    expect(shrunk('a.b.c'), (width: 50, height: 10));
    expect(shrunk('a-1'), (width: 30, height: 10));
    expect(shrunk('abcdef'), (width: 60, height: 10));
  });
}
