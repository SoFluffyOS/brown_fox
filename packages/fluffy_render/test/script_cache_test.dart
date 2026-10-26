import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(
  String html, {
  required bool cache,
  double width = 300,
  FontResolver? fonts,
}) {
  final document = FluffyDocument(
    fonts:
        fonts ??
        FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  // Plain text breaks into lines in Dart before the cache is asked.
  document.layout.scripts.enabled = cache;
  document.layout.plainLines.enabled = false;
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

String _list(int items) {
  final out = StringBuffer('<ul>');
  for (var index = 0; index < items; index++) {
    out.write(
      '<li>the same words again and again so that this wraps at the width</li>',
    );
  }
  out.write('</ul>');
  return out.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pages = {
    'a list of one sentence':
        '<ul><li>a sentence that wraps onto more than one '
        'line of this narrow page</li><li>a sentence that wraps onto more than '
        'one line of this narrow page</li><li>another</li></ul>',
    'repeated cells':
        '<table><tr><td>yes</td><td>no</td></tr><tr><td>yes</td><td>no</td></tr>'
        '<tr><td>yes</td><td>no</td></tr></table>',
    'the same words in different styles':
        '<p>same <b>same</b> same</p><p>same <b>same</b> same</p>'
        '<p style="font-size:20px">same <b>same</b> same</p>',
    'the same words in other colours and decorations':
        '<p>see <a href="#">this page</a> now</p>'
        '<p style="color:#c00">see <u>this page</u> now</p>'
        '<p style="text-decoration:line-through">see this page now</p>'
        '<p style="font-weight:bold">see this page now</p>',
    'the same words wrapping and not':
        '<div style="width:60px">words that wrap at sixty</div>'
        '<div style="width:60px;white-space:nowrap">words that wrap at sixty</div>',
    'a word wider than its box':
        '<div style="width:50px;overflow-wrap:break-word">unbreakableword</div>'
        '<div style="width:50px;overflow-wrap:break-word">unbreakableword</div>',
    'text beside a float':
        '<div style="float:left;width:80px">words words words</div>'
        '<p>words words words words words words</p>'
        '<p>words words words words words words</p>',
    'text with an inline block':
        '<p>before <span style="display:inline-block">box</span> after</p>'
        '<p>before <span style="display:inline-block">box</span> after</p>',
    'inline blocks in lines aligned apart':
        '<p>before <span style="display:inline-block;width:30px">box</span> '
        'after and more words that wrap</p>'
        '<p style="text-align:center">before <span style="display:inline-block;'
        'width:30px">box</span> after and more words that wrap</p>'
        '<p>before <span style="display:inline-block;width:30px">box</span> '
        'after and more words that wrap</p>',
    'raised text':
        '<p>a claim<sup>1</sup> and another<sup>2</sup> that wrap on</p>'
        '<p>a claim<sup>1</sup> and another<sup>2</sup> that wrap on</p>',
    'cells holding raised text':
        '<table><tr><td>a claim<sup>1</sup> here</td><td>more</td></tr>'
        '<tr><td>a claim<sup>1</sup> here</td><td>more</td></tr></table>',
    'boxes of other sizes':
        '<p>a <span style="display:inline-block;width:30px">b</span> c</p>'
        '<p>a <span style="display:inline-block;width:40px">b</span> c</p>',
    'preformatted text':
        '<pre>line one\nline two</pre><pre>line one\nline two</pre>',
    'inline boxes with padding':
        '<p>see <span style="padding:0 4px">this</span> now</p>'
        '<p>see <span style="padding:0 4px">this</span> now</p>'
        '<p>see <span style="padding:0 6px">this</span> now</p>',
    'inline boxes with padding of a percentage':
        '<div style="width:120px"><p>a <span style="padding-left:10%">b</span>'
        ' c d e f g h</p></div>'
        '<div style="width:200px"><p>a <span style="padding-left:10%">b</span>'
        ' c d e f g h</p></div>',
    'ellipsis':
        '<div style="width:60px;white-space:nowrap;overflow:hidden;'
        'text-overflow:ellipsis">a long line that gets cut</div>'
        '<div style="width:60px;white-space:nowrap;overflow:hidden;'
        'text-overflow:ellipsis">a long line that gets cut</div>',
  };

  group('numbers learned from one paragraph serve an equal one', () {
    pages.forEach((name, html) {
      test('$name lays out as it does without the cache', () {
        final cached = _document(html, cache: true);
        final alone = _document(html, cache: false);
        expect(_boxes(cached), _boxes(alone));
      });
    });

    test('a list of equal items is shaped once', () {
      final document = _document(_list(40), cache: true);
      expect(document.layout.scripts.hits, greaterThanOrEqualTo(39));
    });

    test('equal items in other colours are shaped once', () {
      final items = [
        for (var index = 0; index < 40; index++)
          '<li style="color:#${(index * 40503).toRadixString(16).padLeft(6, '0').substring(0, 6)}">'
              'the same words again and again so that this wraps</li>',
      ];
      final document = _document('<ul>${items.join()}</ul>', cache: true);
      expect(document.layout.scripts.hits, greaterThanOrEqualTo(39));
    });

    test('equal items with padded inline boxes are shaped once', () {
      final items = [
        for (var index = 0; index < 20; index++)
          '<li>the same <b style="padding-left:1px">words</b> again</li>',
      ];
      final document = _document('<ul>${items.join()}</ul>', cache: true);
      expect(document.layout.scripts.hits, greaterThanOrEqualTo(19));
    });

    test('equal paragraphs holding boxes place them from the numbers', () {
      final items = [
        for (var index = 0; index < 20; index++)
          '<li>words <span style="display:inline-block;width:20px">x</span> '
              'and a claim<sup>1</sup> that wraps</li>',
      ];
      final document = _document('<ul>${items.join()}</ul>', cache: true);
      // The item, the box's word and the raised number, each shaped once.
      expect(document.layout.shapedParagraphs, lessThan(6));
      final alone = _document('<ul>${items.join()}</ul>', cache: false);
      expect(_boxes(document), _boxes(alone));
    });

    test('equal cells holding boxes are measured once', () {
      final rows = [
        for (var index = 0; index < 20; index++)
          '<tr><td>a claim<sup>1</sup> that is measured</td></tr>',
      ];
      final document = _document('<table>${rows.join()}</table>', cache: true);
      expect(document.layout.measuredParagraphs, lessThan(6));
    });

    test('a page of a thousand equal items builds almost no paragraphs', () {
      final document = _document(_list(1000), cache: true, width: 400);
      expect(document.layout.scripts.hits, greaterThanOrEqualTo(999));
      expect(document.layout.paragraphs.length, lessThanOrEqualTo(8));
    });

    test('a paragraph taken from the numbers is built again to be drawn', () {
      final document = _document(_list(10), cache: true);
      final engine = document.layout;
      final runs = [for (final list in engine.store.runs.values) ...list];
      expect(runs, isNotEmpty);
      final run = runs.last;
      expect(engine.paragraphs[run.id], isNull);
      final paragraph = engine.inline.paragraphFor(run);
      expect(paragraph.height, run.height);
      expect(engine.paragraphs[run.id], same(paragraph));
    });

    test('a font that arrives makes the numbers stale', () {
      final fonts = FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      );
      final document = _document(_list(5), cache: true, fonts: fonts);
      final hits = document.layout.scripts.hits;
      fonts.alias('arial', 'Ahem');
      document.layout.store.invalidateAll();
      document.layout.layoutDocument(300, 600);
      // Nothing from before the alias is used: the first run is shaped again
      // and only the equal items after it hit.
      expect(document.layout.scripts.hits - hits, lessThan(5));
    });
  });

  group('a box that changes width a little', () {
    String page(int items, {required bool long}) {
      final out = StringBuffer();
      for (var index = 0; index < items; index++) {
        final words = switch (long) {
          true => 'item $index has words enough to wrap onto a second line',
          false => 'item $index',
        };
        out.write('<p class="row">$words</p>');
      }
      return out.toString();
    }

    void narrow(FluffyDocument document, String css) {
      document.styles.addAuthorSheet(css);
      document.styles.resolveAll();
      document.layout.store.invalidateAll();
      document.layout.layoutDocument(300, 600);
    }

    test('one line that still fits is not shaped again', () {
      final html = page(30, long: false);
      final cached = _document(html, cache: true);
      final hits = cached.layout.scripts.hits;
      narrow(cached, '.row { padding-left: 1px }');
      expect(cached.layout.scripts.hits - hits, greaterThanOrEqualTo(30));
      final alone = _document(html, cache: false);
      narrow(alone, '.row { padding-left: 1px }');
      expect(_boxes(cached), _boxes(alone));
    });

    test('lines that wrap are laid out again at the new width', () {
      final html = page(10, long: true);
      final cached = _document(html, cache: true);
      narrow(cached, '.row { padding-left: 100px }');
      final alone = _document(html, cache: false);
      narrow(alone, '.row { padding-left: 100px }');
      expect(_boxes(cached), _boxes(alone));
    });

    test('a working set over the bound keeps what it reads again', () {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.layout.scripts.limit = 8;
      document.layout.plainLines.enabled = false;
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString(page(6, long: true));
      document.pump(300, 600);
      final hits = document.layout.scripts.hits;
      document.layout.store.invalidateAll();
      document.layout.layoutDocument(300, 600);
      expect(document.layout.scripts.hits - hits, greaterThanOrEqualTo(4));
    });
  });
}
