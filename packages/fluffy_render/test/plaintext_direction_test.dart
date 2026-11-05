import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A block of unicode-bidi: plaintext reads in the direction its text's
// first strong letter gives (rules P2 and P3), not its own `direction`:
// its lines start on that side (numbers from headless Chrome's ordering).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'font:10px/10px Ahem';
  const box =
      '<i id="b" style="display:inline-block;width:10px;height:10px"></i>';

  test('Hebrew first: the line reads from the right', () {
    final doc = layoutHtml(
      '<div style="width:200px;$font;unicode-bidi:plaintext">'
      'א $box</div>',
    );
    expect(doc.boxOf('b').x, closeTo(170, 0.5));
  });

  test('Latin first under dir=rtl: the line reads from the left', () {
    final doc = layoutHtml(
      '<div dir="rtl" style="width:200px;$font;unicode-bidi:plaintext">'
      'ab $box</div>',
    );
    expect(doc.boxOf('b').x, closeTo(30, 0.5));
  });

  test('an isolated element is passed over for the first strong letter', () {
    final doc = layoutHtml(
      '<div style="width:200px;$font;unicode-bidi:plaintext">'
      '<bdi>ab</bdi> א $box</div>',
    );
    expect(doc.boxOf('b').x, closeTo(140, 0.5));
  });
}
