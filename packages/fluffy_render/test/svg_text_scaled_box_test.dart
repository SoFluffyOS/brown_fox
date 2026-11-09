import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// The box of SVG text spans its font's ascent and descent rounded at the
// size the text is drawn at on the screen, as Chrome scales the font of
// text in a picture drawn smaller or larger than its user units: basecamp's
// hill chart, 1008 user units drawn 541.66px wide, has 10.9-unit labels
// whose boxes Chrome gives 8px, where rounding at 10.9 units gave 7.52.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double heightOf(String svg) {
    final doc = layoutHtml('<!DOCTYPE html><body style="margin:0">$svg');
    return ClientRects(doc.layout).of(doc.byId('t')).single.height;
  }

  test('text in a picture drawn smaller than its user units', () {
    // Ahem: ascent 0.8 and descent 0.2 em. At 10.9 units drawn 0.5374
    // times: 4.686 and 1.172px, rounded to 5 and 1.
    expect(
      heightOf(
        '<svg width="541.66" height="144.22" viewBox="0 0 1008 268">'
        '<text id="t" x="10" y="100" style="font:10.9px Ahem">AB</text>'
        '</svg>',
      ),
      closeTo(6, 0.01),
    );
  });

  test('text in a picture drawn at its own size keeps its box', () {
    expect(
      heightOf(
        '<svg width="200" height="100">'
        '<text id="t" x="10" y="50" style="font:10.9px Ahem">AB</text>'
        '</svg>',
      ),
      closeTo(11, 0.01),
    );
  });
}
