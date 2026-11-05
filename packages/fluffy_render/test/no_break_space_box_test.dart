import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A no-break space allows no break before the box after it, so a word, the
// space and an inline block hold together in the narrowest line, as Chrome
// measures them (headless Chrome: abc&nbsp; and a 50px inline block need
// 80.25px where the text alone is 30.25); Wikipedia's infobox cell
// "3.13.7<sup>[3]</sup>&nbsp;<img>" set its column 17px narrower than
// Chrome's, measured apart at the superscript, which the text engine sets
// as a box of its own, and at the space.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double cellWidth(String content) {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      'table{width:1px;border-spacing:0}td{padding:0}'
      '.box{display:inline-block;width:50px;height:10px}</style>'
      '<table><tr><td id="cell">$content</td></tr></table>',
    );
    return doc.boxOf('cell').width;
  }

  test('a word, a no-break space and a box are one piece', () {
    expect(cellWidth('abc&nbsp;<span class="box"></span>'), closeTo(114, 0.05));
    expect(
      cellWidth('x abc&nbsp;<span class="box"></span>'),
      closeTo(114, 0.05),
    );
  });

  test('a raised inline element holds to the text it touches', () {
    expect(
      cellWidth('abc<sup style="font-size:8px">[1]</sup>'),
      closeTo(72, 0.05),
    );
    expect(
      cellWidth('abc <sup style="font-size:8px">[1]</sup>'),
      closeTo(48, 0.05),
    );
    expect(
      cellWidth(
        'ab<sup style="font-size:8px">[1]</sup>&nbsp;<span class="box">'
        '</span>',
      ),
      closeTo(122, 0.05),
    );
  });

  test('a space or nothing before the box lets the line break there', () {
    expect(cellWidth('abc <span class="box"></span>'), 50);
    expect(cellWidth('abc<span class="box"></span>'), 50);
  });
}
