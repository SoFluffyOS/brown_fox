import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The auto margins of a positioned box share the room its insets leave
// only when both insets are set; with either one auto they are 0, and a
// box beside a block whose text is `-webkit-center` is not moved by it,
// as Chrome places it (github.com's heading anchors, `left: -28px;
// margin: auto`, were centred in the heading). Where both insets leave
// less than the box, the end margin gives way, the left one where the
// block reads from the right.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto margins of a positioned box follow its insets', () {
    String box(String id, String style, {String dir = 'ltr', String? align}) =>
        '<div dir="$dir" style="position:relative;width:600px;height:50px;'
        'text-align:${align ?? 'start'}">'
        '<div id="$id" style="position:absolute;top:0;width:100px;'
        'height:20px;margin:auto;$style"></div></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '${box('a', 'left:-28px')}'
      '${box('b', 'right:40px')}'
      '${box('c', '')}'
      '${box('d', 'left:10px;right:30px')}'
      '${box('e', 'left:10px;right:30px;margin-right:50px')}'
      '${box('f', 'left:300px;right:300px')}'
      '${box('g', 'left:300px;right:300px', dir: 'rtl')}'
      '${box('h', 'left:20px', dir: 'rtl')}'
      '${box('i', 'left:10px;margin:0', align: '-webkit-center')}',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i'])
          doc.boxOf(id).x,
      ],
      [-28, 460, 0, 240, 420, 300, 200, 20, 10],
    );
  });
}
