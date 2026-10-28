import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs are one em wide, so at 10px "aa" is 20px across. A border that
/// two cells share is as wide as the widest that meets there, and each side
/// holds half of it, as Chrome has it (checked with tool/line_probe.sh, page
/// tcollapse and the tables of rtl).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument table(String attrs, String first, String second) => layoutHtml(
    '<table id="t" style="border-collapse:collapse;font:10px/10px Ahem;$attrs">'
    '<tr><td id="a" style="padding:0;$first">aa</td>'
    '<td id="b" style="padding:0;$second">bb</td></tr></table>',
    width: 400,
    height: 200,
  );

  double width(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).width;
  double left(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).left;
  double height(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).height;

  test('a border cells share takes half of its width in each', () {
    final doc = table('', 'border:2px solid', 'border:2px solid');
    expect(width(doc, 'a'), 22);
    expect(width(doc, 'b'), 22);
    expect(width(doc, 't'), 46);
    expect(height(doc, 'a'), 12);
    expect(height(doc, 't'), 14);
  });

  test('the wider of two borders on a line is the one that is drawn', () {
    final doc = table(
      '',
      'border:2px solid;border-right-width:6px',
      'border:2px solid;border-left-width:8px',
    );
    expect(width(doc, 'a'), 25);
    expect(width(doc, 'b'), 25);
    expect(width(doc, 't'), 52);
  });

  test('a hidden border takes the line from all the others', () {
    final doc = table(
      '',
      'border:4px solid',
      'border:2px solid;border-left:hidden',
    );
    expect(width(doc, 'a'), 22);
    expect(width(doc, 'b'), 21);
    expect(width(doc, 't'), 46);
  });

  test('a table that reads from the right puts its first cell there', () {
    final doc = table(
      'direction:rtl',
      'border:2px solid;border-right-width:6px',
      'border:2px solid;border-left-width:8px',
    );
    // The first cell is at the right, with its wider border on the right.
    expect(width(doc, 'a'), 22 + 2);
    expect(left(doc, 'a'), greaterThan(left(doc, 'b')));
    expect(width(doc, 't'), 56);
  });

  test('a row border is shared with the cells under it', () {
    final doc = layoutHtml(
      '<table id="t" style="border-collapse:collapse;font:10px/10px Ahem">'
      '<tr id="r" style="border-bottom:4px solid"><td id="a" style="padding:0">'
      'aa</td></tr><tr><td id="b" style="padding:0;border-top:2px solid">bb'
      '</td></tr></table>',
      width: 400,
      height: 200,
    );
    expect(height(doc, 'a'), 12);
    expect(height(doc, 'b'), 12);
  });

  test('separate borders are left as they were', () {
    final doc = layoutHtml(
      '<table id="t" style="border-spacing:0;font:10px/10px Ahem"><tr>'
      '<td id="a" style="padding:0;border:2px solid">aa</td></tr></table>',
      width: 400,
      height: 200,
    );
    expect(width(doc, 'a'), 24);
  });

  test('script still reads the border as written', () {
    final doc = table('', 'border:2px solid', 'border:2px solid');
    final written = doc.layout.styles.styleOf(doc.byId('a'));
    expect(written.pxOf(Prop.borderLeftWidth), 2);
  });
}
