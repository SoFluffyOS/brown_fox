import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// In quirks mode a form has a bottom margin of 1em, from the browser's
// quirks style, and it is no quirky margin a table cell drops: it stays
// inside the cell, as Chrome lays it out (Hacker News' footer, its search
// form the last block of a cell, 13px short). In standards mode a form
// has none.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a form has a bottom margin of 1em in quirks mode', () {
    const page =
        '<body style="margin:0;font:10px/10px Ahem">'
        '<table cellspacing="0" cellpadding="0"><tr><td id="cell">'
        '<form><div style="height:20px"></div></form></td></tr></table>'
        '<form id="free"><div style="height:20px"></div></form>'
        '<div id="after" style="height:5px"></div></body>';
    final quirks = layoutHtml(page);
    // A table resets its font size in quirks mode, so the em is 16px
    // there (probe t555 gives the same).
    expect(quirks.boxOf('cell').height, 36);
    expect(quirks.boxOf('after').y - quirks.boxOf('free').y, 30);
    final standards = layoutHtml('<!DOCTYPE html>$page');
    expect(standards.boxOf('cell').height, 20);
    expect(standards.boxOf('after').y - standards.boxOf('free').y, 20);
  });
}
