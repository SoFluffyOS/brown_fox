import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Grids of an auto row and a `1fr` row nested [depth] deep, each in the
/// `1fr` row of the one around it: every level is measured, then stretched
/// to its row.
String _grids(int depth) {
  if (depth == 0) return '<p>leaf text that wraps in the box</p>';
  return '<div style="display:grid;grid-template-rows:auto 1fr;padding:1px">'
      '<p>level $depth</p>${_grids(depth - 1)}</div>';
}

/// Flex columns nested [depth] deep, each a growing item of the one around
/// it, with a line of text above the next.
String _columns(int depth) {
  if (depth == 0) return '<p>leaf</p>';
  return '<div style="display:flex;flex-direction:column;flex:1">'
      '<p>column $depth</p>${_columns(depth - 1)}</div>';
}

/// Grids nested [depth] deep as basecamp.com's app picture nests them: in
/// one area, a box sized by its `aspect-ratio`, which has the grid size its
/// column again, and a size-contained grid that the row stretches, holding
/// the next.
String _pictures(int depth) {
  if (depth == 0) return '<p>leaf text</p>';
  return '<div style="display:grid">'
      '<div style="grid-area:1/1;aspect-ratio:3/2;min-height:0">'
      '<p>screen $depth</p></div>'
      '<div style="grid-area:1/1;contain:size;display:grid;'
      'grid-template-rows:minmax(0,1fr)">${_pictures(depth - 1)}</div></div>';
}

/// [inner] in the first of two grid columns whose second is 400px tall, so
/// the first is stretched past what it holds.
String _stretched(String inner) =>
    '<div style="display:grid;grid-template-columns:1fr 1fr">'
    '<div id="outer" style="display:grid">$inner</div>'
    '<div style="height:400px"></div></div><div id="tail">after</div>';

/// Growing flex columns over a stack of picture grids in a column [width]
/// wide and 900px tall: each item is measured, then flexed or stretched.
String _column(String width) =>
    '<div id="outer" style="width:$width;height:900px;display:flex;'
    'flex-direction:column">${_columns(3)}${_pictures(6)}</div>'
    '<div id="tail">after</div>';

int _elements(FluffyDocument doc) => [
  for (var node = 0; node < doc.arena.length; node++)
    if (doc.arena.isElement(node)) node,
].length;

String _boxes(FluffyDocument doc) {
  final out = StringBuffer();
  final arena = doc.arena;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    out.writeln('$node ${doc.layout.borderBoxInDocument(node)}');
  }
  return out.toString();
}

int _lastParagraph(FluffyDocument doc) {
  var last = DocumentArena.noNode;
  for (var node = 0; node < doc.arena.length; node++) {
    if (doc.arena.isElement(node) && doc.arena.tagAtom[node] == Atoms.p) {
      last = node;
    }
  }
  return last;
}

void main() {
  for (final (name, html) in [
    ('nested grids', _stretched(_grids(12))),
    ('nested flex columns', _stretched(_columns(12))),
    ('grids and columns in turn', _stretched(_grids(4) + _columns(4))),
    ('picture grids', _stretched(_pictures(8))),
    ('flex columns over picture grids', _column('600px')),
    // The picture's ratio gives its column a width a few millionths of a
    // pixel off the one the grid had, which the cache tells apart: every
    // level below is laid out at both.
    ('picture grids of a width a float cannot hold', _column('585.5312809px')),
  ]) {
    test('$name are laid out a few times each', () {
      final doc = layoutHtml(html, width: 1280, height: 2000);
      expect(doc.layout.blocksLaidOut, lessThan(_elements(doc) * 3));
    });

    test('$name keep both layouts when the box around them is laid out '
        'again', () {
      final doc = layoutHtml(html, width: 1280, height: 2000);
      // Laid out again, the box measures its items and stretches them as
      // it did: each finds both of its layouts kept.
      final boxes = _boxes(doc);
      for (var round = 0; round < 2; round++) {
        doc.arena.markDirty(doc.byId('outer'), DirtyFlags.layout);
        final before = doc.layout.blocksLaidOut;
        doc.pump(1280, 2000);
        expect(doc.layout.blocksLaidOut - before, lessThan(8));
        expect(_boxes(doc), boxes);
      }
    });

    test('$name lay out as from scratch after an edit deep inside', () {
      final doc = layoutHtml(html, width: 1280, height: 2000);
      const longer = 'a much longer leaf text that wraps over several lines';
      final leaf = doc.arena.firstChildIdx[_lastParagraph(doc)];
      doc.arena.textOverrides[leaf] = longer;
      doc.arena.markDirty(leaf, DirtyFlags.all);
      doc.pump(1280, 2000);
      final fresh = layoutHtml(html, width: 1280, height: 2000);
      final freshLeaf = fresh.arena.firstChildIdx[_lastParagraph(fresh)];
      fresh.arena.textOverrides[freshLeaf] = longer;
      fresh.layout.store.invalidateAll();
      fresh.arena.markDirty(freshLeaf, DirtyFlags.all);
      fresh.pump(1280, 2000);
      expect(_boxes(doc), _boxes(fresh));
    });
  }

  test('a stretched grid item fills its row at every level', () {
    final doc = layoutHtml(_stretched(_grids(6)), width: 600, height: 2000);
    final outer = doc.boxOf('outer');
    expect(outer.height, 400);
    // Each grid's 1fr row reaches the bottom of the grid's content box, one
    // pixel of padding in from the one around it.
    var node = doc.arena.firstChildIdx[doc.byId('outer')];
    var bottom = outer.y + outer.height;
    var depth = 0;
    while (node != DocumentArena.noNode) {
      if (doc.arena.isElement(node) && doc.arena.tagAtom[node] == Atoms.div) {
        final box = doc.box(node);
        final inset = switch (depth) {
          0 => 0.0,
          _ => 1.0,
        };
        expect(box.y + box.height, closeTo(bottom - inset, 0.01));
        bottom = box.y + box.height;
        depth++;
        node = doc.arena.firstChildIdx[node];
        continue;
      }
      node = doc.arena.nextSiblingIdx[node];
    }
    expect(depth, 6);
  });
}
