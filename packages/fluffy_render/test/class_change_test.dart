import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const css =
      '.hot { background: #ffd; border-color: #c90 } '
      'p { margin: 0 } .row { display: block; height: 30px } .tall { height: 80px }';
  const html =
      '<div id="a" class="row"><p id="p">words in a '
      'paragraph</p></div><div id="b" style="height:20px">after</div>';

  test('a class that only paints does not lay anything out again', () {
    final doc = layoutHtml(html, css: css, width: 300);
    final before = doc.layout.blocksLaidOut;
    final classAtom = doc.arena.atoms.intern('class');
    doc.arena.setAttribute(doc.byId('a'), classAtom, 'row hot');
    doc.pump(300, 600);
    expect(doc.layout.blocksLaidOut, before);
    expect(doc.arena.dirtyFlags[doc.byId('a')] & DirtyFlags.paint, isNonZero);
  });

  test('a class that only paints starts no layout pass at all', () {
    final doc = layoutHtml(html, css: css, width: 300);
    final passes = doc.layout.pass;
    final classAtom = doc.arena.atoms.intern('class');
    doc.arena.setAttribute(doc.byId('a'), classAtom, 'row hot');
    doc.pump(300, 600);
    expect(doc.layout.pass, passes);
    expect(
      doc.styles.styleOf(doc.byId('a')).numberOf(Prop.borderTopColor).toInt(),
      0xFFCC9900,
    );
  });

  test('a class that changes the size still moves what follows', () {
    final doc = layoutHtml(html, css: css, width: 300);
    expect(doc.boxOf('b').y, 30);
    final classAtom = doc.arena.atoms.intern('class');
    doc.arena.setAttribute(doc.byId('a'), classAtom, 'row tall');
    doc.pump(300, 600);
    expect(doc.boxOf('a').height, 80);
    expect(doc.boxOf('b').y, 80);
  });

  test('removing the class that sized a box lays it out again', () {
    final doc = layoutHtml(
      html.replaceFirst('class="row"', 'class="row tall"'),
      css: css,
      width: 300,
    );
    final classAtom = doc.arena.atoms.intern('class');
    doc.arena.setAttribute(doc.byId('a'), classAtom, 'row');
    doc.pump(300, 600);
    expect(doc.boxOf('a').height, 30);
    expect(doc.boxOf('b').y, 30);
  });

  test('a class that only recolours text draws it in the new colour', () async {
    // The link's text is drawn from its block's paragraph, which no layout
    // builds again when only a colour changes.
    final doc = layoutHtml(
      '<p id="p">some words <a href="#">a link</a></p>',
      css:
          'body { margin: 0; font-size: 30px } a { color: #000 } '
          '.red a { color: #f00 }',
      width: 400,
      height: 60,
    );
    int reddish(Pixels pixels) {
      var count = 0;
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 400; x++) {
          final color = pixels.at(x, y);
          if ((color >> 16 & 255) > 150 && (color >> 8 & 255) < 80) count++;
        }
      }
      return count;
    }

    expect(reddish(await renderPixels(doc, width: 400, height: 60)), 0);
    doc.arena.setAttribute(
      doc.byId('p'),
      doc.arena.atoms.intern('class'),
      'red',
    );
    expect(
      reddish(await renderPixels(doc, width: 400, height: 60)),
      isPositive,
    );
  });
}
