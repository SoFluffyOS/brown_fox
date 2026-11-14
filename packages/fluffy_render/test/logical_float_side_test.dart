import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `float` and `clear` of `inline-start` / `inline-end` take the side the
/// direction of the block around them starts or ends on, as Chrome lays
/// them out: right and left in a block that reads from the right (probes
/// t1120 j, t1127 n / p).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String dir, String body) =>
      '<div dir="$dir" style="width:300px;overflow:hidden">$body</div>';

  const start =
      '<div id="s" style="float:inline-start;width:60px;height:20px"></div>';
  const end =
      '<div id="e" style="float:inline-end;width:60px;height:20px"></div>';

  test('in a block that reads from the left they float left and right', () {
    final laid = layoutHtml(page('ltr', '$start$end'));
    expect(laid.boxOf('s').x, 0);
    expect(laid.boxOf('e').x, 240);
  });

  test('in a block that reads from the right they float right and left', () {
    final laid = layoutHtml(page('rtl', '$start$end'));
    expect(laid.boxOf('s').x, 240);
    expect(laid.boxOf('e').x, 0);
  });

  test('the side is the block\'s, whatever the float\'s own direction', () {
    final laid = layoutHtml(
      page(
        'rtl',
        '<div id="s" dir="ltr" style="float:inline-start;width:60px;'
            'height:20px"></div>',
      ),
    );
    expect(laid.boxOf('s').x, 240);
  });

  test('inside an inline of the other direction, the block\'s side', () {
    final ltr = layoutHtml(
      page(
        'ltr',
        '<span dir="rtl">ab<span id="s" style="float:inline-start;'
            'width:60px;height:20px"></span>cd</span>',
      ),
    );
    expect(ltr.boxOf('s').x, 0);
    final rtl = layoutHtml(
      page(
        'rtl',
        '<span dir="ltr"><b><span id="e" style="float:inline-end;'
            'width:60px;height:20px"></span>ab</b></span>',
      ),
    );
    expect(rtl.boxOf('e').x, 0);
  });

  test('clear: inline-start clears the floats on the starting side', () {
    final laid = layoutHtml(
      page(
        'rtl',
        '<div style="float:right;width:60px;height:20px"></div>'
            '<div style="float:left;width:60px;height:40px"></div>'
            '<div id="c" style="clear:inline-start;height:10px"></div>',
      ),
    );
    expect(laid.boxOf('c').y, 20);
  });
}
