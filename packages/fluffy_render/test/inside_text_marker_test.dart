import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside marker that is text, a number or a ::marker content string,
// is set at the start of the first line in the marker's style, and the
// line's text follows it, as Chrome lays it out. A number takes a full
// stop and a space after it. It used to be drawn outside and take no room.
// Every Ahem glyph is an em wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } ol, ul { margin: 0; padding-left: 40px; '
      'font: 16px/20px Ahem; list-style-position: inside } '
      'span { display: inline-block }';

  double textX(String body, {String extra = ''}) {
    final doc = layoutHtml('<!DOCTYPE html>$body', css: '$css $extra');
    return doc.boxOf('t').x;
  }

  test('a number takes its room with a full stop and a space', () {
    expect(textX('<ol><li><span id="t">x</span></li></ol>'), closeTo(88, 0.01));
    expect(
      textX('<ol start="10"><li><span id="t">x</span></li></ol>'),
      closeTo(104, 0.01),
    );
  });

  test('a content string takes its room in the marker font', () {
    expect(
      textX(
        '<ul><li><span id="t">x</span></li></ul>',
        extra: 'li::marker { content: "AB"; font-size: 10px }',
      ),
      closeTo(60, 0.01),
    );
  });

  test('the number is drawn at the start of the line', () async {
    final doc = layoutHtml(
      '<!DOCTYPE html><ol><li><span>x</span></li></ol>',
      css: '$css ol { color: black; padding-left: 60px }',
      width: 200,
      height: 20,
    );
    final pixels = await renderPixels(doc, width: 200, height: 20);
    expect(pixels.inkIn(0, 0, 60, 20), 0);
    expect(pixels.inkIn(60, 0, 108, 20), greaterThan(0));
  });
}
