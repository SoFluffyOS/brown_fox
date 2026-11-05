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

  group('columns and row groups', () {
    FluffyDocument grid(String body, {String attrs = ''}) => layoutHtml(
      '<table id="t" style="border-collapse:collapse;font:10px/10px Ahem;'
      '$attrs">$body</table>',
      width: 400,
      height: 200,
    );

    test('a column border is shared with the cells along it', () {
      final doc = grid(
        '<col style="border-left:4px solid">'
        '<col style="border-right:6px solid">'
        '<tr><td id="a" style="padding:0">aa</td>'
        '<td id="b" style="padding:0">bb</td></tr>',
      );
      expect(width(doc, 'a'), 22);
      expect(width(doc, 'b'), 23);
      expect(width(doc, 't'), 50);
    });

    test('a column border on top and bottom closes the column', () {
      final doc = grid(
        '<col style="border-top:4px solid;border-bottom:6px solid">'
        '<tr><td id="a" style="padding:0">aa</td></tr>',
      );
      expect(height(doc, 'a'), 15);
      expect(height(doc, 't'), 20);
    });

    test('a column group covers the columns it spans', () {
      final doc = grid(
        '<colgroup span="2" style="border:4px solid"></colgroup>'
        '<tr><td id="a" style="padding:0">aa</td>'
        '<td id="b" style="padding:0">bb</td></tr>',
      );
      expect(width(doc, 'a'), 22);
      expect(width(doc, 'b'), 22);
      expect(height(doc, 'a'), 14);
      expect(width(doc, 't'), 48);
    });

    test('a column that spans two has its borders between them too', () {
      final doc = grid(
        '<col span="2" style="border-left:4px solid">'
        '<tr><td id="a" style="padding:0">aa</td>'
        '<td id="b" style="padding:0">bb</td></tr>',
      );
      expect(width(doc, 'a'), 24);
      expect(width(doc, 'b'), 22);
      expect(width(doc, 't'), 48);
    });

    test('columns are counted from the right in a table that reads so', () {
      final doc = grid(
        '<col style="border-left:4px solid">'
        '<col style="border-right:6px solid">'
        '<tr><td id="a" style="padding:0">aa</td>'
        '<td id="b" style="padding:0">bb</td></tr>',
        attrs: 'direction:rtl',
      );
      expect(width(doc, 'a'), 23);
      expect(width(doc, 'b'), 23);
      expect(width(doc, 't'), 46);
    });

    test('a row group border closes the rows it holds', () {
      final doc = grid(
        '<thead style="border-bottom:4px solid"><tr>'
        '<td id="a" style="padding:0">aa</td></tr></thead>'
        '<tbody><tr><td id="b" style="padding:0">bb</td></tr></tbody>',
      );
      expect(height(doc, 'a'), 12);
      expect(height(doc, 'b'), 12);
      expect(height(doc, 't'), 24);
    });

    test('a row group border at the sides closes each of its rows', () {
      final doc = grid(
        '<tbody style="border-left:6px solid;border-right:2px solid"><tr>'
        '<td id="a" style="padding:0">aa</td></tr></tbody>',
      );
      expect(width(doc, 'a'), 24);
      expect(width(doc, 't'), 28);
    });

    test('the wider of a row group and a cell border is drawn', () {
      final doc = grid(
        '<tbody style="border-left:6px solid"><tr>'
        '<td id="a" style="padding:0;border-left:2px solid">aa</td></tr>'
        '</tbody>',
      );
      expect(width(doc, 'a'), 23);
    });

    test('a hidden column border takes the line from a cell', () {
      final doc = grid(
        '<col style="border-right:hidden"><col>'
        '<tr><td id="a" style="padding:0;border-right:4px solid">aa</td>'
        '<td id="b" style="padding:0">bb</td></tr>',
      );
      expect(width(doc, 'a'), 20);
      expect(width(doc, 'b'), 20);
    });
  });

  test('a 1px border two cells share is drawn whole in one pixel', () async {
    final doc = layoutHtml(
      '<table style="border-collapse:collapse;font:10px/10px Ahem;'
      'color:white;margin:0"><tr>'
      '<td style="padding:0;border:1px solid black">aa</td>'
      '<td style="padding:0;border:1px solid black">bb</td></tr></table>',
      width: 100,
      height: 40,
    );
    final pixels = await renderPixels(doc, width: 100, height: 40);
    // The table starts at 0; the outer border, then 20px of text, then
    // the border between the cells.
    expect(pixels.at(0, 5), 0xFF000000);
    expect(pixels.at(21, 5), 0xFF000000);
    expect(pixels.at(5, 0), 0xFF000000);
  });
}
