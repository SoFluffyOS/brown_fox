import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

void main() {
  test('getComputedStyle writes both radii of an elliptical corner', () {
    expect(
      eval('''
        const d = document.createElement('div');
        document.body.append(d);
        const out = [];
        for (const v of ['40px/20px', '10px 20px / 5px', '50%', '1px 2px',
            '50% / 10%']) {
          d.style.cssText = 'border-radius:' + v;
          const c = getComputedStyle(d);
          out.push(c.borderRadius + '|' + c.borderTopLeftRadius + '|' +
            c.borderTopRightRadius);
        }
        result = out.join(';');
      '''),
      "'40px / 20px|40px 20px|40px 20px;10px 20px / 5px|10px 5px|20px 5px;"
      "50%|50%|50%;1px 2px|1px|2px;50% / 10%|50% 10%|50% 10%'",
    );
  });

  test('getComputedStyle reads the decoration longhands', () {
    expect(
      eval('''
        const d = document.createElement('div');
        document.body.append(d);
        d.style.cssText = 'font-size:20px;text-decoration:underline wavy 3px;'
          + 'text-underline-offset:0.5em;text-decoration-skip-ink:none;'
          + 'text-underline-position:under;-webkit-box-decoration-break:clone';
        const c = getComputedStyle(d);
        result = [c.textDecorationStyle, c.textDecorationThickness,
          c.textUnderlineOffset, c.textDecorationSkipInk,
          c.textUnderlinePosition, c.boxDecorationBreak].join();
      '''),
      "'wavy,3px,10px,none,under,clone'",
    );
  });
}
