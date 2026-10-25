import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tiles in a grid, each a flex column holding a flex row whose items size
/// by their content, as card layouts do.
String _tiles(int count) {
  final out = StringBuffer(
    '<div id="grid" style="display:grid;'
    'grid-template-columns:repeat(4,1fr);gap:4px">',
  );
  for (var index = 0; index < count; index++) {
    out.write(
      '<div style="display:flex;flex-direction:column;gap:2px">'
      '<div style="display:flex;justify-content:space-between">'
      '<b id="b$index">title $index</b><span>$index</span></div>'
      '<div style="display:flex;flex-wrap:wrap;gap:2px">'
      '<i style="flex:1 1 20px">one</i><i style="flex:1 1 20px">two</i></div>'
      '<p style="margin:0">words of the tile $index</p></div>',
    );
  }
  out.write('</div>');
  return out.toString();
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

void _setGap(FluffyDocument doc, String gap) {
  final grid = doc.byId('grid');
  doc.arena.setAttribute(
    grid,
    doc.arena.atoms.intern('style'),
    'display:grid;grid-template-columns:repeat(4,1fr);gap:$gap',
  );
  doc.arena.markDirty(grid, DirtyFlags.style | DirtyFlags.layout);
}

void main() {
  test('laying the tiles out at new widths measures nothing again', () {
    final doc = layoutHtml(_tiles(40), width: 600);
    final sizer = doc.layout.intrinsic;
    expect(sizer.measured, greaterThan(0));
    final before = sizer.measured;
    // Wider gaps narrow every column, so every flex item is laid out again,
    // but nothing inside the items changed.
    _setGap(doc, '20px');
    final blocks = doc.layout.blocksLaidOut;
    doc.pump(600, 600);
    expect(doc.layout.blocksLaidOut - blocks, greaterThan(40 * 3));
    expect(sizer.measured - before, 0);
  });

  test('an edit inside an item measures that item again, and only it', () {
    final doc = layoutHtml(_tiles(40), width: 600);
    final sizer = doc.layout.intrinsic;
    final title = doc.byId('b7');
    final text = doc.arena.firstChildIdx[title];
    final before = sizer.measured;
    doc.arena.textOverrides[text] = 'a much longer title for this tile';
    doc.arena.markDirty(text, DirtyFlags.all);
    doc.arena.markDirty(title, DirtyFlags.all);
    doc.pump(600, 600);
    final remeasured = sizer.measured - before;
    expect(remeasured, greaterThan(0));
    expect(remeasured, lessThan(10));
    // The same edit laid out from scratch gives the same boxes.
    final fresh = layoutHtml(_tiles(40), width: 600);
    final freshText = fresh.arena.firstChildIdx[fresh.byId('b7')];
    fresh.arena.textOverrides[freshText] = 'a much longer title for this tile';
    fresh.layout.store.invalidateAll();
    fresh.arena.markDirty(freshText, DirtyFlags.all);
    fresh.pump(600, 600);
    expect(_boxes(doc), _boxes(fresh));
  });

  test('a style change that moves the widths is measured again', () {
    final doc = layoutHtml(_tiles(8), width: 600);
    final title = doc.byId('b3');
    final widthBefore = doc.boxOf('b3').width;
    doc.arena.setAttribute(
      title,
      doc.arena.atoms.intern('style'),
      'font-size:30px',
    );
    doc.arena.markDirty(title, DirtyFlags.style | DirtyFlags.layout);
    doc.pump(600, 600);
    expect(doc.boxOf('b3').width, greaterThan(widthBefore));
    final fresh = layoutHtml(_tiles(8), width: 600);
    fresh.arena.setAttribute(
      fresh.byId('b3'),
      fresh.arena.atoms.intern('style'),
      'font-size:30px',
    );
    fresh.layout.store.invalidateAll();
    fresh.arena.markDirty(fresh.byId('b3'), DirtyFlags.all);
    fresh.pump(600, 600);
    expect(_boxes(doc), _boxes(fresh));
  });
}
