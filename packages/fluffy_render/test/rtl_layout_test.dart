import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double leftOf(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).left;

  const wrap = 'width:300px;font:10px/10px Ahem';

  test('over-constrained margins give way on the left in a block that reads '
      'from the right', () {
    final rtl = layoutHtml(
      '<div dir="rtl" style="$wrap"><div id="b" style="width:100px;'
      'margin-left:20px;margin-right:10px">x</div></div>',
    );
    expect(leftOf(rtl, 'b'), 190);
    final ltr = layoutHtml(
      '<div style="$wrap"><div id="b" style="width:100px;margin-left:20px;'
      'margin-right:10px">x</div></div>',
    );
    expect(leftOf(ltr, 'b'), 20);
  });

  test('a flex row starts at the right edge, a reversed one at the left', () {
    final rtl = layoutHtml(
      '<div dir="rtl" style="display:flex;$wrap"><div id="a" '
      'style="width:40px">A</div><div id="b" style="width:40px">B</div></div>',
    );
    expect(leftOf(rtl, 'a'), 260);
    expect(leftOf(rtl, 'b'), 220);
    final reversed = layoutHtml(
      '<div dir="rtl" style="display:flex;flex-direction:row-reverse;$wrap">'
      '<div id="a" style="width:40px">A</div>'
      '<div id="b" style="width:40px">B</div></div>',
    );
    expect(leftOf(reversed, 'a'), 0);
    expect(leftOf(reversed, 'b'), 40);
  });

  test('a flex item takes its margin on the side it meets first', () {
    final doc = layoutHtml(
      '<div dir="rtl" style="display:flex;$wrap"><div id="a" '
      'style="width:40px;margin-left:5px;margin-right:20px">A</div></div>',
    );
    expect(leftOf(doc, 'a'), 300 - 20 - 40);
  });

  test('the first column of a table that reads from the right is at the '
      'right', () {
    final doc = layoutHtml(
      '<table dir="rtl" style="border-spacing:0;font:10px/10px Ahem">'
      '<tr><td id="a" style="padding:0">aaaa</td>'
      '<td id="b" style="padding:0">bb</td></tr></table>',
    );
    expect(leftOf(doc, 'a') > leftOf(doc, 'b'), isTrue);
    expect(leftOf(doc, 'a'), leftOf(doc, 'b') + 20);
  });

  test('an absolute box with no offsets stands at the right edge where the '
      'parent reads from the right', () {
    final doc = layoutHtml(
      '<div dir="rtl" style="position:relative;$wrap"><div id="a" '
      'style="position:absolute;width:20px;height:10px"></div></div>',
    );
    expect(leftOf(doc, 'a'), 280);
    final left = layoutHtml(
      '<div dir="rtl" style="position:relative;$wrap"><div id="a" '
      'style="position:absolute;left:5px;width:20px;height:10px"></div></div>',
    );
    expect(leftOf(left, 'a'), 5);
  });
}
