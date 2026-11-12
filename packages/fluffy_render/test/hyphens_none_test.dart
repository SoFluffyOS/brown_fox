import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `hyphens: none` keeps a word whole at its soft hyphens, as Chrome does:
/// they are no break opportunities then.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> sizeOf(String style, {String outer = ''}) {
    final page = layoutHtml(
      '<div style="font:10px/10px x;$outer"><div id=c style="$style">'
      'ab&shy;cd&shy;ef gh</div></div>',
    );
    final box = page.boxOf('c');
    return [box.width, box.height];
  }

  test('no break at a soft hyphen under hyphens: none', () {
    expect(sizeOf('width:min-content;hyphens:none'), [60, 20]);
    expect(sizeOf('width:min-content;-webkit-hyphens:none'), [60, 20]);
    expect(sizeOf('width:min-content', outer: 'hyphens:none'), [60, 20]);
    expect(sizeOf('width:30px;hyphens:none'), [30, 20]);
  });

  test('manual breaks there', () {
    expect(sizeOf('width:min-content;hyphens:manual')[1], greaterThan(20));
  });
}
