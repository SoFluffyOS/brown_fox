import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table whose cells stand straight in it, with no row element, stands on
// the baseline of its first cell, as Chrome lines it up: the anonymous row
// they make is its first row. Ahem 10px on 20px lines: the strut is 13px
// above the baseline and 7px below.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><div id="line">x $inner y</div>',
    css:
        'body { margin: 0 } div { font: 10px/20px Ahem } '
        '.c { display: table-cell }',
  );

  test('an inline table of cells stands on its first cell', () {
    final doc = layout(
      '<div id="t" style="display:inline-table;padding:5px">'
      '<div class="c">it</div></div>',
    );
    // 18px of the table above the baseline and 12px below.
    expect(doc.boxOf('t').y, 0);
    expect(doc.boxOf('line').height, 30);
  });

  test('the first cell with a line gives it', () {
    final doc = layout(
      '<div id="t" style="display:inline-table">'
      '<div class="c" style="vertical-align:top"></div>'
      '<div class="c" style="padding-top:4px">it</div></div>',
    );
    expect(doc.boxOf('line').height, 24);
  });
}
