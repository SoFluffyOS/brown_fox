import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline box after a forced break stands at the start of the
// line the break opens, as Chrome puts it, when something follows it on
// that line: the break was written after the box, so the box stood at the
// end of the line before (pico's code samples, Prism's empty token spans
// after each `\n`, and a span after a <br>).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty box after a break starts the next line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div>aaa<br><span id="a"></span>bbb</div>'
      '<pre style="margin:0;font:10px/10px Ahem">'
      '<span>aaa</span><span>\n</span><span id="b"></span>bbb</pre>',
    );
    final rects = ClientRects(doc.layout);
    final a = rects.of(doc.byId('a')).single;
    final b = rects.of(doc.byId('b')).single;
    expect(a.left, closeTo(0, 0.01));
    expect(a.top, closeTo(10, 0.01));
    expect(b.left, closeTo(0, 0.01));
    expect(b.top, closeTo(30, 0.01));
  });
}
