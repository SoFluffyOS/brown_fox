import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Text that does not wrap stays on one line after a vertical bar or a
// hyphen too: its spaces are written as no-break spaces, which hold the
// words around them, but a line may still end between a bar or a hyphen
// and a no-break space after it, and did (shoelace's event tables,
// `{ source: 'close-button' | 'keyboard' | 'overlay' }` in a no-wrap code,
// broke at its bars and squeezed its column). Chrome keeps the whole text
// on its line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no-wrap text does not break after a bar or a hyphen', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="width:40px">x <span style="white-space:nowrap;'
      'padding:0 2px">aa | bb | cc</span></div>'
      '<div id="b" style="width:40px">x <span style="white-space:nowrap">'
      'aa - bb - cc</span></div>'
      '<table style="width:60px;border-spacing:0"><tr>'
      '<td style="padding:0">xxxx yyyy</td><td id="c" style="padding:0">'
      '<code style="white-space:nowrap;padding:0 2px">aa | bb</code>'
      '</td></tr></table>',
    );
    // The text before, then the whole no-wrap text on the next line.
    expect(doc.boxOf('a').height, 20);
    expect(doc.boxOf('b').height, 20);
    // The cell is as wide as its code, which does not wrap: 7 glyphs and
    // the padding.
    expect(doc.boxOf('c').width, closeTo(74, 0.05));
  });
}
