import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(
  String html, {
  required bool reuse,
  double width = 300,
}) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    ),
  );
  document.layout.measured.enabled = reuse;
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  document.pump(width, 600);
  return document;
}

/// Every element's box, as the engine laid it out.
List<String> _boxes(FluffyDocument document) {
  final arena = document.arena;
  final engine = document.layout;
  return [
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node))
        '${arena.atoms.resolve(arena.tagAtom[node])} '
            '${engine.x(node)} ${engine.y(node)} '
            '${engine.width(node)} ${engine.height(node)}',
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pages = {
    'a table of text cells':
        '<table><tr><td>hello world and more</td><td>another cell here</td>'
        '<td>third</td></tr><tr><td>row two text</td><td>x</td><td>y z</td></tr>'
        '</table>',
    'flex items':
        '<div style="display:flex"><div>hello world</div><div>second item</div>'
        '<div style="flex:1">third</div></div>',
    'a shrink-to-fit float':
        '<div style="float:left">float text here and there</div><p>after</p>',
    'an inline block with text':
        '<p>before <span style="display:inline-block">block text</span> after</p>',
    'text that never wraps':
        '<table><tr><td style="white-space:nowrap">no wrap at all in here</td>'
        '<td>wraps when it must</td></tr></table>',
    'a long word wider than its cell':
        '<table style="width:60px"><tr><td>unbreakableunbreakable</td>'
        '<td>short</td></tr></table>',
    'text with an indent':
        '<div style="float:left;text-indent:20px">indented text here</div>',
    'text and an image':
        '<table><tr><td>caption <img width="20" height="10"> more</td></tr>'
        '</table>',
    'text that breaks anywhere':
        '<table style="width:90px"><tr>'
        '<td style="overflow-wrap:anywhere">hello wonderfulworld and more</td>'
        '<td style="word-break:break-word">another cellwithalongword</td>'
        '</tr></table>',
    'kept spaces that break anywhere':
        '<table><tr><td style="white-space:break-spaces;'
        'overflow-wrap:anywhere">two  spaces  here</td></tr></table>',
  };

  group('a measured paragraph is laid out again instead of shaped again', () {
    pages.forEach((name, html) {
      test('$name lays out as it does without reuse', () {
        final shared = _document(html, reuse: true);
        final alone = _document(html, reuse: false);
        expect(_boxes(shared), _boxes(alone));
      });
    });

    test('a table of text takes over what measuring shaped', () {
      final document = _document(pages['a table of text cells']!, reuse: true);
      expect(document.layout.measured.reused, greaterThanOrEqualTo(6));
    });

    test('text that breaks anywhere takes over its words shaped whole', () {
      final document = _document(
        pages['text that breaks anywhere'] ?? '',
        reuse: true,
      );
      expect(document.layout.measured.reused, greaterThanOrEqualTo(2));
    });

    test('text with other boxes in it is shaped for the layout itself', () {
      final document = _document(pages['text and an image']!, reuse: true);
      expect(document.layout.measured.reused, 0);
    });

    test('a page of many measured cells never holds more than 256', () {
      final cells = StringBuffer('<table>');
      for (var row = 0; row < 150; row++) {
        cells.write(
          '<tr><td>row $row left</td><td>row $row right text</td></tr>',
        );
      }
      cells.write('</table>');
      final document = _document(cells.toString(), reuse: true, width: 500);
      expect(document.layout.paragraphs.length, lessThanOrEqualTo(256));
      expect(document.layout.measured.reused, greaterThan(100));
    });

    test('bare text in a grid is measured once for both its widths', () {
      final document = _document(
        '<div style="display:grid;grid-template-columns:auto auto">'
        'first text<span>second</span></div>',
        reuse: true,
      );
      expect(document.layout.measuredParagraphs, lessThanOrEqualTo(2));
    });

    test('nothing measured is left waiting once the layout is done', () {
      final document = _document(pages['flex items']!, reuse: true);
      final before = document.layout.paragraphs.length;
      document.layout.measured.clear();
      expect(document.layout.paragraphs.length, before);
    });
  });

  group('the paragraph pool', () {
    ui.Paragraph paragraph() {
      final builder = ui.ParagraphBuilder(ui.ParagraphStyle())..addText('x');
      return builder.build()..layout(const ui.ParagraphConstraints(width: 50));
    }

    test('passes a pinned paragraph by when it makes room', () {
      final pool = ParagraphPool(capacity: 4);
      pool
        ..put(1, paragraph(), pinned: true)
        ..put(2, paragraph(), pinned: true);
      for (var key = 10; key < 20; key++) {
        pool.put(key, paragraph());
      }
      expect(pool[1], isNotNull);
      expect(pool[2], isNotNull);
      expect(pool.length, lessThanOrEqualTo(4));
      pool.clear();
    });

    test('hands a paragraph over without disposing it', () {
      final pool = ParagraphPool(capacity: 4);
      final kept = paragraph();
      pool.put(7, kept, pinned: true);
      final taken = pool.take(7);
      expect(taken, same(kept));
      expect(pool[7], isNull);
      expect(taken?.height, greaterThan(0));
      taken?.dispose();
    });
  });
}
