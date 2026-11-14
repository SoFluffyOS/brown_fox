import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline block whose content ends in a table does not stand on the
// table's baseline: Chrome skips tables when it looks for an inline
// block's last line, so one with no line of its own stands on its bottom
// margin edge, a button on the bottom of its content, and a line before the
// table is the one it stands on (probe page t1237 g..l, n, o).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const table =
      '<table cellspacing="0" cellpadding="0" style="margin:0">'
      '<tr><td>X</td></tr></table>';
  const square =
      '<div id="s" style="display:inline-block;width:10px;height:10px">'
      '</div>';

  test('an inline block holding only a table stands on its bottom', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><div id="a" style="display:inline-block">$table</div>'
      '$square</div></body>',
    );
    expect(doc.boxOf('a').height, 10);
    expect(doc.boxOf('a').y, doc.boxOf('s').y);
  });

  test('a table in a block inside the inline block is skipped too', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><div id="a" style="display:inline-block;padding-bottom:4px">'
      '<div>$table</div></div>$square</div></body>',
    );
    expect(doc.boxOf('a').height, 14);
    expect(doc.boxOf('a').y + 14, doc.boxOf('s').y + 10);
  });

  test('a button holding a table stands on its content bottom', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><button id="a" style="font:inherit;border:0;'
      'padding:0 0 4px">$table</button>$square</div></body>',
    );
    expect(doc.boxOf('a').height, 14);
    expect(doc.boxOf('a').y, doc.boxOf('s').y);
  });

  test('a line before the table is the one it stands on', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><div id="a" style="display:inline-block">X$table</div>'
      '$square</div></body>',
    );
    expect(doc.boxOf('a').height, 20);
    // Its baseline is 8 below its top, the square's bottom on it.
    expect(doc.boxOf('a').y + 8, doc.boxOf('s').y + 10);
  });
}
