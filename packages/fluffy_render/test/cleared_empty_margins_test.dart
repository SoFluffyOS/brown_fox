import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An empty box with clearance stands below the float, and the margins after
/// it collapse with its own top and bottom margin counted from where its top
/// margin starts, as CSS 2.1 8.3.1 has it and Chrome lays it out (probe
/// t907).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double nextTop(String margins, String nextMargin) {
    final laid = layoutHtml(
      '<div style="width:300px;overflow:hidden">'
      '<div style="float:left;width:50px;height:40px"></div>'
      '<div id="c" style="clear:left;margin:$margins"></div>'
      '<div id="n" style="height:20px;margin-top:$nextMargin"></div></div>',
    );
    expect(laid.boxOf('c').y, 40);
    return laid.boxOf('n').y;
  }

  test('the next box counts from the cleared box top margin', () {
    expect(nextTop('10px 0 30px', '20px'), 60);
    expect(nextTop('10px 0 30px', '0'), 60);
    expect(nextTop('10px 0 30px', '50px'), 80);
    expect(nextTop('30px 0 10px', '0'), 40);
    expect(nextTop('10px 0 -5px', '20px'), 45);
    expect(nextTop('-10px 0 30px', '0'), 70);
    expect(nextTop('0', '20px'), 60);
  });

  test('a cleared empty last child gives its box that height', () {
    final laid = layoutHtml(
      '<div id="b" style="width:300px;overflow:hidden">'
      '<div style="float:left;width:50px;height:40px"></div>'
      '<div style="clear:left;margin:10px 0 30px"></div></div>',
    );
    expect(laid.boxOf('b').height, 60);
  });
}
