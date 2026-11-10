import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A block container aligns its content in the room a set height leaves as
// its `align-content` asks: `center` and the spacings that fall back to it
// put it in the middle, `end` at the bottom, and content that overflows
// stays at the top. Any value but `normal` gives the block a formatting
// context of its own, so its children's margins stay inside it. A table
// cell's `align-content` wins over its vertical-align. The places are
// Chrome's (basecamp's statistic pills, `align-content: center` in a block
// 37px tall).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a block aligns its content as align-content asks', () {
    String block(String id, String style, {String child = ''}) =>
        '<div style="height:100px;margin-bottom:10px;$style">'
        '<p id="$id" style="margin:0;height:20px;$child"></p></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '${block('a', 'align-content:center')}'
      '${block('b', 'align-content:end')}'
      '${block('c', 'align-content:space-between')}'
      '${block('d', 'align-content:space-around')}'
      '${block('e', 'align-content:center;height:10px', child: 'height:40px')}'
      '${block('f', 'align-content:center', child: 'margin-top:30px')}'
      '${block('g', 'align-content:start', child: 'margin-top:30px')}'
      '<div style="display:table-cell;height:100px;vertical-align:top;'
      'align-content:end"><p id="h" style="margin:0;height:20px;width:30px">'
      '</p></div>',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'])
          doc.boxOf(id).y,
      ],
      [40, 110 + 80, 220, 330 + 40, 440, 460 + 25 + 30, 570 + 30, 680 + 80],
    );
  });

  // An inline block after it shares the baseline of its centred line,
  // 20px down the line the 50px box starts.
  test('an inline block whose content is centred stands on its text', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><div id="box" style="display:inline-block;height:50px;'
      'align-content:center">x</div>'
      '<div id="out" style="display:inline-block">y</div></div>',
    );
    expect(doc.boxOf('box').y, 0);
    expect(doc.boxOf('out').y, 20);
  });
}
