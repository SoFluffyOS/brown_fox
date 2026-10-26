import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every element's border box and every line run's geometry, for comparing
/// a layout kept in parts with one from scratch.
String _geometry(FluffyDocument doc) {
  final out = StringBuffer();
  final arena = doc.arena;
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    out.writeln('$node ${doc.layout.borderBoxInDocument(node)}');
    for (final run in doc.layout.store.runs[node] ?? const <InlineRun>[]) {
      out.writeln(
        '  run ${run.x} ${run.y} ${run.width} ${run.layoutWidth} '
        '${run.height} ${run.baseline} ${run.atomicOffsets}',
      );
    }
  }
  return out.toString();
}

/// [html] laid out [width] wide, then given [classes] on the body. The
/// classes come and go once first, so the words are known and the lines
/// broken in Dart, as on a page that has been shown a while.
({FluffyDocument doc, int reused}) _toggled(
  String html, {
  required String css,
  required String classes,
  double width = 400,
}) {
  final doc = layoutHtml(html, css: css, width: width);
  final body = doc.byTag('body');
  final classAtom = doc.arena.atoms.intern('class');
  doc.arena.setAttribute(body, classAtom, classes);
  doc.pump(width, 600);
  doc.arena.setAttribute(body, classAtom, '');
  doc.pump(width, 600);
  final before = doc.layout.inline.runsReused;
  doc.arena.setAttribute(body, classAtom, classes);
  doc.pump(width, 600);
  return (doc: doc, reused: doc.layout.inline.runsReused - before);
}

/// What laying [doc] out again from nothing gives, beside what it has now.
({String kept, String fresh}) _keptAndFresh(FluffyDocument doc) {
  final kept = _geometry(doc);
  doc.layout.scripts.clear();
  doc.layout.store.invalidateAll();
  doc.arena.markDirty(doc.layout.rootElement(), DirtyFlags.layout);
  doc.pump(doc.layout.viewportWidth, doc.layout.viewportHeight);
  return (kept: kept, fresh: _geometry(doc));
}

void main() {
  // Eight words, enough for the Dart breaker to learn them.
  const words =
      '<div id="box"><p id="p">aaa bbb ccc ddd eee fff ggg hhh</p></div>';

  test('a block narrowed by its padding keeps lines that break the same', () {
    // Lines of 70px in a 105px box: "aaa bbb", "ccc ddd" and so on.
    const css = 'div { width: 105px } .pad p { padding-left: 10px }';
    final doc = layoutHtml(words, css: css);
    final run = doc.layout.store.runs[doc.byId('p')]?.single;
    final toggled = _toggled(words, css: css, classes: 'pad');
    expect(toggled.reused, 1);
    expect(toggled.doc.boxOf('p').height, 40);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
    expect(run, isNotNull);
  });

  test('a block narrowed past a line lays its lines out again', () {
    // 65px no longer holds "aaa bbb".
    const css = 'div { width: 105px } .pad p { padding-left: 40px }';
    final toggled = _toggled(words, css: css, classes: 'pad');
    expect(toggled.reused, 0);
    expect(toggled.doc.boxOf('p').height, 80);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a block widened until a word fits back lays its lines out again', () {
    // At 115px "ccc" joins the first line.
    const css = 'div { width: 105px } .wide div { width: 115px }';
    final toggled = _toggled(words, css: css, classes: 'wide');
    expect(toggled.reused, 0);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a change inside the run lays it out again', () {
    const html = '<div><p id="p">aaa <span>bbb</span> ccc</p></div>';
    const css = '.pad p, .pad span { padding-left: 1px }';
    final toggled = _toggled(html, css: css, classes: 'pad');
    expect(toggled.reused, 0);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('centred lines move with the width, so they are laid out again', () {
    const css = 'p { text-align: center } .pad p { padding-left: 2px }';
    final toggled = _toggled(words, css: css, classes: 'pad');
    expect(toggled.reused, 0);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a run kept at its own width keeps the width its long word takes', () {
    const html = '<div><p id="p">aaaaaaaaaa</p></div>';
    const css = 'p { width: 50px } .pad p { padding-left: 3px }';
    final toggled = _toggled(html, css: css, classes: 'pad');
    expect(toggled.reused, 1);
    final run = toggled.doc.layout.store.runs[toggled.doc.byId('p')]?.single;
    expect(run?.layoutWidth, greaterThan(50));
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a row of boxes narrowed by a pixel keeps its lines', () {
    final boxes = [
      for (var index = 0; index < 40; index++)
        '<span style="display:inline-block;width:30px;height:20px"></span>',
    ].join(' ');
    final html = '<div id="wall">$boxes</div>';
    const css = '.pad div { padding-left: 1px }';
    final toggled = _toggled(html, css: css, classes: 'pad');
    expect(toggled.reused, 1);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('boxes of a set width are not laid out again in a narrower row', () {
    final boxes = [
      for (var index = 0; index < 40; index++)
        '<span style="display:inline-block;width:30px;height:20px">'
            '<i>x</i></span>',
    ].join(' ');
    final html = '<div id="wall">$boxes</div>';
    const css = '.pad div { padding-left: 1px }';
    final doc = layoutHtml(html, css: css);
    final body = doc.byTag('body');
    final classAtom = doc.arena.atoms.intern('class');
    final before = doc.layout.blocksLaidOut;
    doc.arena.setAttribute(body, classAtom, 'pad');
    doc.pump(400, 600);
    // The div and the boxes above it, none of the forty.
    expect(doc.layout.blocksLaidOut - before, lessThan(10));
    final both = _keptAndFresh(doc);
    expect(both.kept, both.fresh);
  });

  test('a box sized by a percentage of the row is laid out again', () {
    final boxes = [
      for (var index = 0; index < 10; index++)
        '<span style="display:inline-block;width:5%;height:20px"></span>',
    ].join(' ');
    final html = '<div id="wall">$boxes</div>';
    const css = '.pad div { padding-left: 20px }';
    final toggled = _toggled(html, css: css, classes: 'pad');
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a row of boxes narrowed past a box lays its lines out again', () {
    final boxes = [
      for (var index = 0; index < 40; index++)
        '<span style="display:inline-block;width:30px;height:20px"></span>',
    ].join(' ');
    final html = '<div id="wall">$boxes</div>';
    const css = '.pad div { padding-left: 30px }';
    final toggled = _toggled(html, css: css, classes: 'pad');
    expect(toggled.reused, 0);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('a box that changes size inside a kept row lays the row out again', () {
    final boxes = [
      for (var index = 0; index < 10; index++)
        '<span class="b" style="display:inline-block;height:20px"></span>',
    ].join(' ');
    final html = '<div id="wall">$boxes</div>';
    const css = '.b { width: 30px } .big .b { width: 35px }';
    final toggled = _toggled(html, css: css, classes: 'big');
    expect(toggled.reused, 0);
    final both = _keptAndFresh(toggled.doc);
    expect(both.kept, both.fresh);
  });

  test('text of a kept run is drawn in the colour it changed to', () async {
    const html =
        '<div><p id="p">aa bb cc dd ee ff <a href="#">link</a></p></div>';
    const css =
        'body { font-size: 20px } a { color: #000 } '
        '.red p { padding-left: 1px } .red a { color: #f00 }';
    final doc = layoutHtml(html, css: css, width: 400, height: 100);
    final body = doc.byTag('body');
    final classAtom = doc.arena.atoms.intern('class');
    int reddish(Pixels pixels) {
      var count = 0;
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 400; x++) {
          final color = pixels.at(x, y);
          if ((color >> 16 & 255) > 150 && (color >> 8 & 255) < 80) count++;
        }
      }
      return count;
    }

    // Once there and back, so the lines are broken in Dart.
    doc.arena.setAttribute(body, classAtom, 'red');
    doc.pump(400, 100);
    doc.arena.setAttribute(body, classAtom, '');
    expect(reddish(await renderPixels(doc, width: 400, height: 100)), 0);
    final before = doc.layout.inline.runsReused;
    doc.arena.setAttribute(body, classAtom, 'red');
    expect(
      reddish(await renderPixels(doc, width: 400, height: 100)),
      isPositive,
    );
    expect(doc.layout.inline.runsReused - before, 1);
  });

  test('the script cache answers a width where the lines break the same', () {
    const html =
        '<p style="width:105px">aaa bbb ccc ddd eee fff ggg hhh</p>'
        '<p style="width:104px">aaa bbb ccc ddd eee fff ggg hhh</p>';
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    doc.loadString(html);
    final hits = doc.layout.scripts.hits;
    doc.pump(400, 600);
    expect(doc.layout.scripts.hits, greaterThan(hits));
  });
}
