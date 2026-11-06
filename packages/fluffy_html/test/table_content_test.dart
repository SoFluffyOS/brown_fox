import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

TableContent read(String html, {int index = 0}) {
  final (arena, _) = parseHtml(html);
  final tables = [
    for (var node = 0; node < arena.length; node++)
      if (arena.tagAtom[node] == Atoms.table) node,
  ];
  final content = TableContent.read(arena, tables[index]);
  if (content == null) fail('no table content');
  return content;
}

void main() {
  group('rows and text', () {
    test('reads header and body rows in order', () {
      final table = read(
        '<table><thead><tr><th>Name</th><th>Qty</th></tr></thead>'
        '<tbody><tr><td>Apple</td><td>3</td></tr>'
        '<tr><td>Pear</td><td>12</td></tr></tbody></table>',
      );
      expect(table.rows.length, 3);
      expect(table.rows[0].map((cell) => cell.text), ['Name', 'Qty']);
      expect(table.rows[0].every((cell) => cell.header), isTrue);
      expect(table.rows[2].map((cell) => cell.text), ['Pear', '12']);
      expect(table.rows[2].any((cell) => cell.header), isFalse);
    });

    test('rendered text drops marks and keeps image alt text', () {
      final table = read(
        '<table><tr><td>a <strong>bold</strong> <code>x</code> '
        '<a href="/u">link</a><br>next <img src="i.png" alt="pic"></td></tr>'
        '</table>',
      );
      expect(table.rows.single.single.text, 'a bold x link next pic');
    });

    test('collapses whitespace and decodes entities', () {
      final table = read(
        '<table><tr><td>  a \n\t b &amp; c &lt;d&gt; </td></tr></table>',
      );
      expect(table.rows.single.single.text, 'a b & c <d>');
    });

    test('a table inside a cell is its text, not rows of the outer table', () {
      final table = read(
        '<table><tr><td>outer<table><tr><td>inner</td></tr></table></td>'
        '<td>b</td></tr></table>',
      );
      expect(table.rows.length, 1);
      expect(table.rows.single.length, 2);
      expect(table.rows.single.first.text, 'outerinner');
    });

    test('is null for a node that is not a table', () {
      final (arena, _) = parseHtml('<p>x</p>');
      expect(TableContent.read(arena, 0), isNull);
    });
  });

  group('tab-separated text', () {
    test('joins cells by tabs and rows by newlines', () {
      final table = read(
        '<table><tr><th>A</th><th>B</th></tr>'
        '<tr><td>1</td><td>2</td></tr></table>',
      );
      expect(table.toTabSeparated(), 'A\tB\n1\t2');
    });

    test('a column span leaves the cells it covers empty', () {
      final table = read(
        '<table><tr><td colspan="2">wide</td><td>c</td></tr>'
        '<tr><td>a</td><td>b</td><td>c</td></tr></table>',
      );
      expect(table.toTabSeparated(), 'wide\t\tc\na\tb\tc');
    });

    test('a row span leaves the cell below empty', () {
      final table = read(
        '<table><tr><td rowspan="2">tall</td><td>b</td></tr>'
        '<tr><td>d</td></tr></table>',
      );
      expect(table.toTabSeparated(), 'tall\tb\n\td');
    });
  });

  group('HTML', () {
    test('keeps inline formatting, links and alignment', () {
      final table = read(
        '<table><thead><tr><th align="right">N</th></tr></thead>'
        '<tbody><tr><td align="right"><strong>b</strong> <em>i</em> '
        '<code>c</code> <a href="https://x.dev/?a=1&amp;b=2">l</a> '
        '<del>d</del></td></tr></tbody></table>',
      );
      final html = table.toHtml();
      expect(html, startsWith('<table'));
      expect(html, endsWith('</table>'));
      expect(html, contains('<th'));
      expect(html, contains('text-align:right'));
      expect(html, contains('<strong>b</strong>'));
      expect(html, contains('<em>i</em>'));
      expect(html, contains('<code>c</code>'));
      expect(html, contains('<a href="https://x.dev/?a=1&amp;b=2">l</a>'));
      expect(html, contains('<del>d</del>'));
    });

    test('escapes text and drops scripts and unknown tags', () {
      final table = read(
        '<table><tr><td>1 &lt; 2 <script>alert(1)</script>'
        '<span onclick="x()">kept</span></td></tr></table>',
      );
      final html = table.toHtml();
      expect(html, contains('1 &lt; 2'));
      expect(html, isNot(contains('script')));
      expect(html, isNot(contains('alert')));
      expect(html, isNot(contains('onclick')));
      expect(html, contains('kept'));
    });

    test('carries spans', () {
      final table = read(
        '<table><tr><td colspan="2" rowspan="3">a</td></tr></table>',
      );
      expect(table.toHtml(), contains('colspan="2"'));
      expect(table.toHtml(), contains('rowspan="3"'));
    });
  });
}
