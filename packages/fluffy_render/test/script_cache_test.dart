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
  document.layout.scripts.enabled = cache;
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
    'preformatted text':
        '<pre>line one\nline two</pre><pre>line one\nline two</pre>',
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
}
