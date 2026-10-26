import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Columns of flex boxes nested [depth] deep, two children per level, with a
/// short and a tall leaf at the bottom.
String _nested(int depth) {
  if (depth == 0) return '<p>leaf text</p><p>more leaf text that is longer</p>';
  final inner = _nested(depth - 1);
  return '<div style="display:flex;flex-direction:column">$inner</div>'
      '<div style="display:flex;flex-direction:column">$inner</div>';
}

String _boxes(FluffyDocument doc) {
  final out = StringBuffer();
  final arena = doc.arena;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    out.writeln('$node ${doc.layout.borderBoxInDocument(node)}');
  }
  return out.toString();
}

void main() {
  test('nested flex columns are laid out once each, not once per level', () {
    final doc = layoutHtml(_nested(6), width: 400);
    final elements = [
      for (var node = 0; node < doc.arena.length; node++)
        if (doc.arena.isElement(node)) node,
    ];
    expect(doc.layout.blocksLaidOut, lessThan(elements.length * 3));
  });

  test('stretched items of unequal height keep their content and grow', () {
    const html =
        '<div id="row" style="display:flex">'
        '<div id="a" style="background:red"><p id="pa">short</p></div>'
        '<div id="b"><p>a much longer text in the second item that wraps '
        'over several lines of this narrow box</p></div></div>';
    final doc = layoutHtml(html, width: 200);
    final a = doc.boxOf('a');
    final b = doc.boxOf('b');
    expect(a.height, b.height);
    expect(doc.boxOf('pa').height, lessThan(a.height));
    final fresh = layoutHtml(html, width: 200);
    fresh.layout.store.invalidateAll();
    fresh.pump(200, 600);
    expect(_boxes(doc), _boxes(fresh));
  });

  test('an edit in a stretched item matches a layout from scratch', () {
    const html =
        '<div style="display:flex"><div><p id="x">one</p></div>'
        '<div><p>two words here and there and everywhere it goes on</p></div>'
        '</div><div id="tail">after</div>';
    final doc = layoutHtml(html, width: 200);
    final paragraph = doc.byId('x');
    final text = doc.arena.firstChildIdx[paragraph];
    doc.arena.textOverrides[text] =
        'now this first item is very much longer than before and wraps a lot';
    doc.arena.markDirty(text, DirtyFlags.all);
    doc.arena.markDirty(paragraph, DirtyFlags.all);
    doc.pump(200, 600);
    final fresh = layoutHtml(html, width: 200);
    final freshText = fresh.arena.firstChildIdx[fresh.byId('x')];
    fresh.arena.textOverrides[freshText] =
        'now this first item is very much longer than before and wraps a lot';
    fresh.layout.store.invalidateAll();
    fresh.arena.markDirty(freshText, DirtyFlags.all);
    fresh.pump(200, 600);
    expect(_boxes(doc), _boxes(fresh));
  });

  test('fractional widths still find their cached layout after an edit', () {
    final out = StringBuffer();
    for (var index = 0; index < 200; index++) {
      out.write(
        '<div style="width:33.3333%"><p id="p$index">row $index</p></div>',
      );
    }
    final doc = layoutHtml(out.toString(), width: 400);
    final paragraph = doc.byId('p100');
    final text = doc.arena.firstChildIdx[paragraph];
    final before = doc.layout.blocksLaidOut;
    doc.arena.textOverrides[text] = 'changed';
    doc.arena.markDirty(text, DirtyFlags.all);
    doc.arena.markDirty(paragraph, DirtyFlags.all);
    doc.pump(400, 600);
    expect(doc.layout.blocksLaidOut - before, lessThan(20));
  });

  group('an edit below a box laid out through display: contents', () {
    const long =
        'now this cell is very much longer than before and wraps a lot';
    for (final (name, html) in [
      (
        'a table body',
        '<table style="width:200px"><tbody><tr><td><span id="x">one</span>'
            '</td></tr></tbody></table><div id="tail">after</div>',
      ),
      (
        'a contents wrapper',
        '<div style="width:200px"><div style="display:contents">'
            '<p><span id="x">one</span></p></div></div>'
            '<div id="tail">after</div>',
      ),
    ]) {
      test('in $name reaches the boxes above it', () {
        final doc = layoutHtml(html, width: 400);
        // A first edit, laid out, and a second: the second must still get
        // past the box that is not laid out itself.
        for (final text in ['two', long]) {
          final node = doc.arena.firstChildIdx[doc.byId('x')];
          doc.arena.textOverrides[node] = text;
          doc.arena.markDirty(node, DirtyFlags.all);
          doc.pump(400, 600);
        }
        final fresh = layoutHtml(
          html.replaceFirst('>one<', '>$long<'),
          width: 400,
        );
        expect(doc.boxOf('tail'), fresh.boxOf('tail'));
      });
    }
  });
}
