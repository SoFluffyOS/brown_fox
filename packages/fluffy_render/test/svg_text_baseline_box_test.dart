import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// The box of SVG text whose `dominant-baseline` or `alignment-baseline`
// moves it stands where the text is drawn, as Chrome measures it: central
// text is drawn half its ascent less its descent lower, and its box went
// with it only on paint (basecamp's hill chart labels, `dominant-baseline:
// central`, had boxes 2.5px high).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double topOf(String style) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<svg width="200" height="100">'
      '<text id="t" x="10" y="50" style="font:20px Ahem;$style">AB</text>'
      '</svg>',
    );
    return ClientRects(doc.layout).of(doc.byId('t')).single.top;
  }

  test('the box of text moved to another baseline goes with it', () {
    // Ahem at 20px: ascent 16 and descent 4, so the box spans 34 to 54
    // on the alphabetic baseline at 50.
    expect(topOf(''), closeTo(34, 0.01));
    // Central: (16 - 4) / 2 = 6 lower.
    expect(topOf('dominant-baseline:central'), closeTo(40, 0.01));
    expect(topOf('alignment-baseline:central'), closeTo(40, 0.01));
    // Hanging: 0.8 of the ascent lower.
    expect(topOf('dominant-baseline:hanging'), closeTo(46.8, 0.01));
  });
}
