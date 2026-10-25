import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _load(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

List<String> _boxes(FluffyDocument document) => [
  for (var node = 0; node < document.arena.length; node++)
    if (document.arena.isElement(node))
      '$node ${document.layout.borderBoxInDocument(node)}',
];

String _words(int index) => 'item $index ${'word ' * (index % 6)}';

String _items(int count, String prefix, {String style = ''}) => [
  for (var index = 0; index < count; index++)
    '<div id="$prefix$index" style="$style">${_words(index)}</div>',
].join();

/// Long pages whose length is in the items of one flex, grid or table box,
/// or in the inline blocks of one paragraph.
final Map<String, String> _pages = {
  'inline blocks of a fixed width':
      '<main>${_items(800, 'i', style: 'display:inline-block;width:90px;'
          'margin:2px;padding:1px;border:1px solid')}</main>',
  'inline blocks of their own width, with words between':
      '<p style="margin:4px">${[for (var index = 0; index < 600; index++) 'w$index <span id="i$index" style="display:inline-block;'
            'vertical-align:top">${_words(index)}<br>${'x ' * (index % 3)}</span> '].join()}</p>',
  'column flex':
      '<div style="display:flex;flex-direction:column;gap:4px;padding:3px">'
      '${_items(400, 'i')}</div>',
  'column flex, items not stretched':
      '<div style="display:flex;flex-direction:column;align-items:center">'
      '${_items(400, 'i', style: 'margin:2px 0')}</div>',
  'wrapped tiles':
      '<div style="display:flex;flex-wrap:wrap;gap:6px">'
      '${_items(800, 'i', style: 'flex:1 1 90px')}</div>',
  'wrapped tiles of a fixed width':
      '<div style="display:flex;flex-wrap:wrap;align-items:center">'
      '${_items(800, 'i', style: 'width:90px;margin:3px')}</div>',
  'auto-fill grid':
      '<div style="display:grid;gap:8px;padding:8px;'
      'grid-template-columns:repeat(auto-fill,minmax(90px,1fr))">'
      '${_items(800, 'i')}</div>',
  'grid with sized rows':
      '<div style="display:grid;grid-template-columns:1fr 1fr 1fr;'
      'grid-auto-rows:minmax(30px,auto);row-gap:5px">'
      '${_items(800, 'i')}</div>',
  'table':
      '<table>${[for (var row = 0; row < 500; row++) '<tr id="r$row"><td id="i$row">${_words(row)}</td><td>cell</td><td>${'x ' * (row % 4)}</td></tr>'].join()}</table>',
  'table with a cell spanning rows':
      '<table style="border-spacing:2px"><tr><td rowspan="3">tall ${'w ' * 40}'
      '</td><td>a</td></tr><tr><td>b</td></tr><tr><td>c</td></tr>'
      '${[for (var row = 0; row < 500; row++) '<tr><td id="i$row">${_words(row)}</td><td>cell</td></tr>'].join()}</table>',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final MapEntry(key: name, value: html) in _pages.entries) {
    group(name, () {
      test('a viewport pump estimates the items below the view', () {
        final document = _load(html)..pump(400, 600, visibleBottom: 600);
        final deferral = document.layout.deferral;
        expect(deferral.isComplete, isFalse);
        expect(deferral.isDeferred(document.byId('i390')), isTrue);
        final full = _load(html)..pump(400, 600);
        for (final id in ['i0', 'i3', 'i10']) {
          final node = document.byId(id);
          expect(deferral.isExact(node), isTrue, reason: id);
          expect(document.rect(id), full.rect(id), reason: id);
        }
      });

      test('scrolling down a screen at a time ends with the full layout', () {
        final document = _load(html);
        var bottom = 600.0;
        for (var passes = 0; passes < 500; passes++) {
          final height = document.pump(400, 600, visibleBottom: bottom);
          if (document.layout.deferral.isComplete) break;
          bottom = (bottom + 600).clamp(0, height);
        }
        expect(document.layout.deferral.isComplete, isTrue);
        final full = _load(html)..pump(400, 600);
        expect(_boxes(document), _boxes(full));
      });

      test('a geometry read lays out exactly what places the item', () {
        final document = _load(html)..pump(400, 600, visibleBottom: 600);
        final full = _load(html)..pump(400, 600);
        for (final id in ['i200', 'i390']) {
          final node = document.byId(id);
          document.layoutFor(node);
          expect(document.layout.deferral.isExact(node), isTrue, reason: id);
          expect(
            document.layout.borderBoxInDocument(node),
            full.layout.borderBoxInDocument(full.byId(id)),
            reason: id,
          );
        }
      });
    });
  }

  test('a paragraph of inline blocks laid out further down starts from a '
      'line far above, leaves out boxes far below, and ends as a full '
      'layout does', () {
    final html = _pages['inline blocks of a fixed width'] ?? '';
    final document = _load(html);
    var bottom = 600.0;
    var height = document.pump(400, 600, visibleBottom: bottom);
    final main = document.byTag('main');
    final first = document.layout.store.runs[main]?.single;
    expect(first?.tailNodes, isNotEmpty);
    expect(first?.headItems, 0);
    var reused = false;
    for (var passes = 0; passes < 500; passes++) {
      if (document.layout.deferral.isComplete) break;
      bottom = (bottom + 600).clamp(0, height);
      height = document.pump(400, 600, visibleBottom: bottom);
      final run = document.layout.store.runs[main]?.single;
      if ((run?.headItems ?? 0) > 0) reused = true;
    }
    expect(reused, isTrue);
    final full = _load(html)..pump(400, 600);
    expect(_boxes(document), _boxes(full));
  });

  test('a flex column of a set height lays all its items out', () {
    final html =
        '<div style="display:flex;flex-direction:column;height:20000px">'
        '${_items(400, 'i', style: 'flex:1')}</div>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isDeferred(document.byId('i390')), isFalse);
  });

  test('an estimated table row is neither painted nor hit', () {
    final html = _pages['table'] ?? '';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    final row = document.byId('r450');
    expect(document.layout.deferral.isDeferred(row), isTrue);
    final top = document.layout.borderBoxInDocument(row).top;
    final hit = InteractionController(document).hitTest(5, 2, top);
    expect(hit, isNot(document.byId('i450')));
  });

  test('a grid item with an absolute box of its own is laid out', () {
    final html =
        '<div style="display:grid;grid-template-columns:1fr 1fr">'
        '${_items(600, 'i')}<div id="far" style="height:10px">'
        '<span id="abs" style="position:absolute;top:0;left:0;width:9px;'
        'height:9px"></span></div></div>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isDeferred(document.byId('far')), isFalse);
    final full = _load(html)..pump(400, 600);
    expect(document.rect('abs'), full.rect('abs'));
  });
}
