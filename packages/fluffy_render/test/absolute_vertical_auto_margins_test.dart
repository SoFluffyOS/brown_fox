import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A positioned box taller than the room its top and bottom insets leave
// still shares that room with its auto margins when it is negative: two
// auto margins split it, so the box stands centred and overflows both
// ways, as Chrome places it (allbirds' brand-message pill, 585px tall in
// 478 with `inset: 0; margin: auto`, stood 53px low).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto margins share a negative room between the insets', () {
    String box(String id, String style) =>
        '<div style="position:relative;width:300px;height:100px">'
        '<div id="$id" style="position:absolute;left:0;width:100px;'
        'height:160px;$style"></div></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '${box('a', 'top:0;bottom:0;margin:auto 0')}'
      '${box('b', 'top:0;bottom:0;margin-top:auto')}'
      '${box('c', 'top:10px;bottom:30px;margin:auto 0')}'
      '${box('d', 'top:10px;bottom:30px;margin:auto 0;height:20px')}',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd']) doc.boxOf(id).y,
      ],
      [-30, 100 - 60, 200 - 40, 300 + 10 + 20],
    );
  });
}
