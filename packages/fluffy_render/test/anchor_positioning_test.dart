import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

FluffyDocument _document(String html, String css) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add(
    'body { margin: 0; font-size: 10px } '
    '.box { position: absolute } $css',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

ui.Rect _box(FluffyDocument document, String id) =>
    document.layout.borderBoxInDocument(document.byId(id));

const _anchorCss =
    '#a { position: absolute; anchor-name: --a; left: 100px; top: 50px; '
    'width: 80px; height: 30px } '
    '#b { position: absolute; anchor-name: --b; left: 10px; top: 560px; '
    'width: 60px; height: 20px }';

const _anchors = '<div id="a"></div><div id="b"></div>';

/// A containing block of 300 by 200 holding the anchor `#a`, 40 by 20 and
/// placed by [anchor], and the box `#t` placed against it by [box], then
/// [more].
String _page(String anchor, String box, {String more = ''}) =>
    '<div id="cb" style="position: relative; width: 300px; '
    'height: 200px"><div id="a" style="position: absolute; '
    'anchor-name: --a; width: 40px; height: 20px; $anchor"></div>'
    '<div id="t" style="position: absolute; position-anchor: --a; '
    '$box"></div>$more</div>';

void main() {
  test('anchor() places an inset at a side of the anchor', () {
    final document = _document(
      '$_anchors<div class="box" id="t"></div><div class="box" id="u"></div>'
          '<div class="box" id="c"></div><div class="box" id="p"></div>',
      '$_anchorCss '
          '#t { position-anchor: --a; top: anchor(bottom); left: anchor(left); '
          'width: 40px; height: 10px } '
          '#u { bottom: anchor(--a top); right: anchor(--a right); '
          'width: 20px; height: 20px } '
          '#c { top: calc(anchor(--a bottom) + 5px); left: anchor(--a center); '
          'width: 10px; height: 10px } '
          '#p { top: anchor(--a 50%); left: anchor(--a outside); '
          'width: 10px; height: 10px }',
    );
    expect(_box(document, 'a'), const ui.Rect.fromLTWH(100, 50, 80, 30));
    expect(_box(document, 't'), const ui.Rect.fromLTWH(100, 80, 40, 10));
    expect(_box(document, 'u'), const ui.Rect.fromLTWH(160, 30, 20, 20));
    expect(_box(document, 'c'), const ui.Rect.fromLTWH(140, 85, 10, 10));
    expect(_box(document, 'p'), const ui.Rect.fromLTWH(180, 65, 10, 10));
  });

  test('anchor-size() sizes a box by its anchor', () {
    final document = _document(
      '$_anchors<div class="box" id="s"></div>',
      '$_anchorCss '
          '#s { top: 0; left: 0; width: anchor-size(--a width); '
          'height: calc(anchor-size(--a height) * 2); padding: 2px }',
    );
    expect(_box(document, 's'), const ui.Rect.fromLTWH(0, 0, 84, 64));
  });

  test('an anchor that cannot be found leaves the fallback or auto', () {
    final document = _document(
      '<p>text</p><div class="box" id="m"></div><div class="box" id="n"></div>',
      '#m { top: anchor(--nope bottom, 7px); left: 3px; width: 10px; '
          'height: 10px } '
          '#n { top: anchor(--nope bottom); left: 5px; width: 10px; '
          'height: 10px }',
    );
    expect(_box(document, 'm').top, 7);
    // Auto: the static position, after the paragraph.
    expect(_box(document, 'n').top, greaterThan(7));
  });

  test('position-area places a box in a region around its anchor', () {
    final document = _document(
      '$_anchors<div class="box" id="br"></div><div class="box" id="top">'
          '</div><div class="box" id="sr"></div><div class="box" id="lc"></div>',
      '$_anchorCss .box { position-anchor: --a } '
          '#br { position-area: bottom right; width: 10px; height: 10px } '
          '#top { position-area: top; width: 20px; height: 8px } '
          '#sr { position-area: bottom span-right; width: 30px; height: 6px } '
          '#lc { position-area: left center; width: 12px; height: 4px }',
    );
    expect(_box(document, 'br'), const ui.Rect.fromLTWH(180, 80, 10, 10));
    expect(_box(document, 'top'), const ui.Rect.fromLTWH(130, 42, 20, 8));
    expect(_box(document, 'sr'), const ui.Rect.fromLTWH(100, 80, 30, 6));
    expect(_box(document, 'lc'), const ui.Rect.fromLTWH(88, 63, 12, 4));
  });

  test('a box that overflows tries its fallbacks in order', () {
    final document = _document(
      '$_anchors<div class="box" id="f"></div><div class="box" id="r">'
          '</div><div class="box" id="k"></div>',
      '$_anchorCss .box { position-anchor: --b; width: 30px; '
          'height: 100px } '
          '#f { top: anchor(bottom); left: anchor(left); '
          'position-try-fallbacks: flip-block } '
          '#r { top: anchor(bottom); left: anchor(right); '
          'position-try-fallbacks: --wide, --above } '
          '@position-try --wide { left: 790px } '
          '@position-try --above { top: auto; bottom: anchor(top) } '
          '#k { position-anchor: --a; top: anchor(bottom); left: anchor(left); '
          'position-try-fallbacks: flip-block }',
    );
    expect(_box(document, 'f'), const ui.Rect.fromLTWH(10, 460, 30, 100));
    expect(_box(document, 'r'), const ui.Rect.fromLTWH(70, 460, 30, 100));
    // It fits where it is, so it stays.
    expect(_box(document, 'k'), const ui.Rect.fromLTWH(100, 80, 30, 100));
  });

  test('an anchor inside a positioned box is measured from that box', () {
    final document = _document(
      '<div id="cb"><span id="x">anchor</span>'
          '<div class="box" id="t"></div></div>',
      '#cb { position: relative; margin: 20px 0 0 30px; padding: 5px; '
          'border: 2px solid } #x { anchor-name: --x; display: inline-block } '
          '#t { top: anchor(--x bottom); left: anchor(--x right); width: 4px; '
          'height: 4px }',
    );
    final anchor = _box(document, 'x');
    final tip = _box(document, 't');
    expect(tip.left, anchor.right);
    expect(tip.top, anchor.bottom);
  });

  test('an inline anchor is measured by its text on the line', () {
    final document = _document(
      '<div id="cb">ab <span id="x">anchor</span> cd'
          '<div class="box" id="t"></div></div>',
      '#cb { position: relative; margin: 20px 0 0 30px; padding: 5px; '
          'border: 2px solid; line-height: 10px } #x { anchor-name: --x } '
          '#t { top: anchor(--x bottom); left: anchor(--x left); width: 4px; '
          'height: 4px }',
    );
    final tip = _box(document, 't');
    // Ahem draws every glyph 10px wide; the span starts after `ab `.
    expect(tip.left, closeTo(30 + 2 + 5 + 30, 0.01));
    expect(tip.top, closeTo(20 + 2 + 5 + 10, 0.01));
  });

  group('try tactics and order', () {
    test('flip-start swaps the start insets, the sizes and the margins', () {
      final document = _document(
        _page(
          'left: 20px; top: 150px',
          'top: anchor(bottom); left: anchor(left); width: 30px; '
              'height: 60px; margin: 1px 2px 3px 4px; '
              'position-try-fallbacks: flip-start',
        ),
        '',
      );
      // Below the anchor it overflows; flipped, it sits to its right, its
      // top at the anchor's top, 60 wide and 30 tall, margins turned.
      expect(_box(document, 't'), const ui.Rect.fromLTWH(61, 154, 60, 30));
    });

    test('tactics combine in the order they are written', () {
      final both = _document(
        _page(
          'left: 200px; top: 150px',
          'top: anchor(bottom); left: anchor(left); width: 30px; '
              'height: 60px; position-try-fallbacks: flip-block flip-inline '
              'flip-start',
        ),
        '',
      );
      expect(_box(both, 't'), const ui.Rect.fromLTWH(140, 140, 60, 30));
      final blockFirst = _document(
        _page(
          'left: 200px; top: 150px',
          'top: anchor(bottom); left: anchor(left); width: 30px; '
              'height: 60px; position-try-fallbacks: flip-block flip-start',
        ),
        '',
      );
      expect(_box(blockFirst, 't'), const ui.Rect.fromLTWH(140, 150, 60, 30));
      final startFirst = _document(
        _page(
          'left: 200px; top: 150px',
          'top: anchor(bottom); left: anchor(left); width: 30px; '
              'height: 60px; position-try-fallbacks: flip-start flip-block',
        ),
        '',
      );
      expect(_box(startFirst, 't'), const ui.Rect.fromLTWH(240, 140, 60, 30));
    });

    test('flip-start turns a position area across its diagonal', () {
      final document = _document(
        _page(
          'left: 20px; top: 150px',
          'position-area: bottom span-right; width: 30px; height: 60px; '
              'position-try-fallbacks: flip-start',
        ),
        '',
      );
      // `right span-bottom`: right of the anchor, from its top down.
      expect(_box(document, 't'), const ui.Rect.fromLTWH(60, 150, 60, 30));
    });

    test('position-try-order tries the position with the most room first', () {
      final document = _document(
        _page(
          'left: 100px; top: 120px',
          'position-area: bottom; width: 30px; height: 10px; '
              'position-try: most-height top, left',
        ),
        '',
      );
      // Left of the anchor the area is the full 200 tall, the most.
      expect(_box(document, 't'), const ui.Rect.fromLTWH(70, 125, 30, 10));
      final byInset = _document(
        _page(
          'left: 100px; top: 120px',
          'top: anchor(bottom); left: 0; width: 30px; height: 10px; '
              'position-try-order: most-block-size; '
              'position-try-fallbacks: --up',
        ),
        '@position-try --up { top: auto; bottom: anchor(top) }',
      );
      expect(_box(byInset, 't'), const ui.Rect.fromLTWH(0, 110, 30, 10));
    });
  });

  group('anchor-center', () {
    test('centres a box on its anchor along either axis', () {
      final document = _document(
        _page(
          'left: 100px; top: 50px',
          'top: anchor(bottom); justify-self: anchor-center; width: 30px; '
              'height: 10px',
          more:
              '<div id="u" style="position: absolute; position-anchor: --a; '
              'left: anchor(right); align-self: anchor-center; width: 30px; '
              'height: 10px"></div><div id="v" style="position: absolute; '
              'position-anchor: --a; top: anchor(bottom); justify-self: '
              'anchor-center; height: 10px"><i style="display: inline-block; '
              'width: 12px; height: 5px"></i></div>',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(105, 70, 30, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(140, 55, 30, 10));
      // Shrunk to its content first.
      expect(_box(document, 'v'), const ui.Rect.fromLTWH(114, 70, 12, 10));
    });

    test('centres the margin box and keeps it in the room it has', () {
      final document = _document(
        _page(
          'left: 5px; top: 50px; width: 20px',
          'top: anchor(bottom); justify-self: anchor-center; width: 60px; '
              'height: 10px',
          more:
              '<div id="u" style="position: absolute; position-anchor: --a; '
              'top: anchor(bottom); left: 0; right: 0; justify-self: '
              'anchor-center; width: 10px; height: 10px; margin-left: 4px">'
              '</div>',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(0, 70, 60, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(12, 70, 10, 10));
    });

    test('centres on the anchor in a position area, and without an anchor '
        'centres in the containing block', () {
      final document = _document(
        _page(
          'left: 100px; top: 50px',
          'position-area: bottom span-right; justify-self: anchor-center; '
              'width: 30px; height: 10px',
          more:
              '<div id="u" style="position: absolute; top: 0; '
              'justify-self: anchor-center; width: 30px; height: 10px"></div>',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(105, 70, 30, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(135, 0, 30, 10));
    });

    test('centres a flex or grid item as center does', () {
      final document = _document(
        '<div id="f" style="display: flex; height: 50px; width: 100px">'
            '<div id="t" style="align-self: anchor-center; width: 30px; '
            'height: 10px"></div></div><div style="display: grid; '
            'grid-template-columns: 100px; grid-template-rows: 50px">'
            '<div id="u" style="justify-self: anchor-center; align-self: '
            'anchor-center; width: 30px; height: 10px"></div></div>',
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(0, 20, 30, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(35, 70, 30, 10));
    });
  });

  group('anchor-size()', () {
    test('sizes min and max sizes and margins', () {
      final document = _document(
        _page(
          'left: 100px; top: 50px',
          'top: 0; left: 0; width: 10px; min-width: anchor-size(width); '
              'height: 100px; max-height: anchor-size(height); margin-left: '
              'anchor-size(height); margin-top: calc(anchor-size(width) / 4)',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(20, 10, 40, 20));
    });

    test('places insets, and falls back without an anchor', () {
      final document = _document(
        _page(
          'left: 100px; top: 50px',
          'top: anchor-size(height); left: calc(anchor-size(width) * 2); '
              'width: 10px; height: 10px',
          more:
              '<div id="u" style="position: absolute; top: '
              'anchor-size(--zz height, 7px); left: anchor-size(--zz width, '
              '9px); width: anchor-size(--zz width, 11px); height: 10px">'
              '</div>',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(80, 20, 10, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(9, 7, 11, 10));
    });

    test('works in margin and inset shorthands', () {
      final document = _document(
        _page(
          'left: 100px; top: 50px',
          'top: 0; left: 0; width: 10px; height: 10px; '
              'margin: anchor-size(height) anchor-size(width)',
          more:
              '<div id="u" style="position: absolute; position-anchor: --a; '
              'inset: anchor(bottom) auto auto anchor(right); width: 10px; '
              'height: 10px"></div>',
        ),
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(40, 20, 10, 10));
      expect(_box(document, 'u'), const ui.Rect.fromLTWH(140, 70, 10, 10));
    });
  });

  group('@position-try', () {
    test('sets sizes, margins and insets, and leaves other properties', () {
      final document = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 10px; padding: 1px; position-try-fallbacks: --x',
        ),
        '@position-try --x { top: anchor(top); left: anchor(right); '
        'margin: 2px 3px; width: 25px; min-height: 15px; padding: 9px }',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(143, 172, 27, 17));
    });

    test('takes logical properties, a default anchor and alignment', () {
      final logical = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 50px; position-try-fallbacks: --x',
        ),
        '@position-try --x { inset-block-start: auto; inset-block-end: '
        'anchor(top); inset-inline-start: anchor(right); block-size: '
        '12px; inline-size: anchor-size(height); margin-inline-start: '
        '4px }',
      );
      expect(_box(logical, 't'), const ui.Rect.fromLTWH(144, 158, 20, 12));
      final other = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 50px; position-try-fallbacks: --x',
        ).replaceFirst(
          '<div id="t"',
          '<div style="position: absolute; left: 10px; top: 20px; '
              'width: 40px; height: 20px; anchor-name: --b"></div><div id="t"',
        ),
        '@position-try --x { position-anchor: --b; top: anchor(bottom) }',
      );
      expect(_box(other, 't'), const ui.Rect.fromLTWH(10, 40, 10, 50));
      final area = _document(
        _page(
          'left: 100px; top: 170px',
          'position-area: bottom; width: 10px; height: 50px; '
              'position-try-fallbacks: --x',
        ),
        '@position-try --x { position-area: top right; justify-self: end; '
        'align-self: start }',
      );
      expect(_box(area, 't'), const ui.Rect.fromLTWH(290, 0, 10, 50));
    });

    test('drops !important, reads var() and keeps the last rule of a name', () {
      final document = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 50px; position-try-fallbacks: --x, --y',
        ),
        '@position-try --x { top: anchor(top) !important; left: 5px } '
        '@position-try --y { top: var(--t); left: 7px } #t { --t: 4px }',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(7, 4, 10, 50));
      final later = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 50px; position-try-fallbacks: --y',
        ),
        '@position-try --y { top: 3px; left: 7px } '
        '@position-try --y { top: 9px }',
      );
      expect(_box(later, 't'), const ui.Rect.fromLTWH(100, 9, 10, 50));
    });

    test('keep to what the author wrote with !important', () {
      // The rule changes the top and the left; the left stays.
      final rule = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); width: 10px; height: 50px; '
              'position-try-fallbacks: --y',
        ),
        '@position-try --y { top: 3px; left: 7px } '
        '#t { left: anchor(left) !important }',
      );
      expect(_box(rule, 't'), const ui.Rect.fromLTWH(100, 3, 10, 50));
    });
  });

  test(
    'a fixed box tries its fallbacks in the view as the page is scrolled',
    () {
      final document = _document(
        '<div style="height: 3000px"></div><div id="a"></div><div id="t"></div>',
        '#a { position: absolute; anchor-name: --a; left: 100px; top: 500px; '
            'width: 40px; height: 20px } '
            '#t { position: fixed; position-anchor: --a; top: anchor(bottom); '
            'left: anchor(left); width: 10px; height: 100px; '
            'position-try-fallbacks: flip-block }',
      );
      // At the top the box does not fit below its anchor, so it goes above.
      void scrollTo(double y) {
        document.layout.setPageScroll(y);
        document.pump(800, 600);
      }

      expect(_box(document, 't').top, 400);
      // It stays above while it fits there, though below would fit now.
      scrollTo(300);
      expect(_box(document, 't').top, 400);
      // The anchor is near the top of the view: above no longer fits.
      scrollTo(450);
      expect(_box(document, 't').top, 520);
      scrollTo(0);
      expect(_box(document, 't').top, 400);
    },
  );

  group('in a box that is not absolutely positioned', () {
    test('anchor-size() and anchor() come to their fallbacks', () {
      final document = _document(
        '$_anchors<div id="r"></div><div id="m"></div><div id="n"></div>'
            '<div id="c"></div><div id="s"></div><div id="p"></div>',
        '$_anchorCss '
            '#r { position: relative; position-anchor: --a; '
            'width: anchor-size(width, 7px); '
            'height: anchor-size(--a height, 9px); top: anchor-size(--a '
            'height, 5px); left: anchor(--a left, 3px) } '
            '#m { margin-left: anchor-size(--a width, 11px); width: 30px; '
            'height: 10px } '
            '#n { min-width: anchor-size(--a width, 11px); '
            'max-height: anchor-size(--a height, 6px); width: 3px; '
            'height: 50px } '
            '#c { position: relative; '
            'width: calc(anchor-size(--a width, 12px) + 1px); height: 10px } '
            '#s { position: sticky; position-anchor: --a; top: 0; '
            'width: anchor-size(width, 7px); height: 10px } '
            '#p { position: fixed; position-anchor: --a; top: 400px; '
            'left: 0; width: anchor-size(width, 7px); height: 10px }',
      );
      final root = document.layout.borderBoxInDocument(document.byId('r'));
      expect(root.size, const ui.Size(7, 9));
      expect(_box(document, 'm').left, 11);
      expect(_box(document, 'n').size, const ui.Size(11, 6));
      expect(_box(document, 'c').width, 13);
      expect(_box(document, 's').width, 7);
      expect(_box(document, 'p').width, 80);
    });

    test('one without a fallback is not valid, so the property is unset', () {
      final document = _document(
        '$_anchors<div id="u"></div>',
        '$_anchorCss #u { height: anchor-size(--a height); width: 30px }',
      );
      expect(_box(document, 'u').size, const ui.Size(30, 0));
    });
  });

  group('scrolling and position-visibility', () {
    // The anchor sits in a scroll box 100 tall; the box outside it.
    const scroller =
        '<div id="cb" style="position: relative; width: 300px; height: '
        '200px"><div id="sc" style="position: absolute; left: 0; top: 0; '
        'width: 100px; height: 100px; overflow: auto"><div style="height: '
        '300px; width: 300px; padding-top: 50px; padding-left: 20px">'
        '<div id="a" style="width: 40px; height: 20px; anchor-name: --a">'
        '</div></div></div>';

    test('a box follows its anchor when the box between scrolls', () {
      final document = _document(
        '$scroller<div class="box" id="t" style="position-anchor: --a; '
            'top: anchor(bottom); left: anchor(right); width: 10px; '
            'height: 10px"></div><div class="box" id="x" style="'
            'position-anchor: --a; top: 150px; left: anchor(right); width: '
            '10px; height: 10px"></div></div>',
        '',
      );
      expect(_box(document, 't'), const ui.Rect.fromLTWH(60, 70, 10, 10));
      final engine = document.layout;
      final passes = engine.pass;
      engine.setScroll(document.byId('sc'), 7, 30);
      document.pump(800, 600);
      // Moved without a layout, in the axes it is placed against the
      // anchor in.
      expect(engine.pass, passes);
      expect(_box(document, 't'), const ui.Rect.fromLTWH(53, 40, 10, 10));
      expect(_box(document, 'x'), const ui.Rect.fromLTWH(53, 150, 10, 10));
      final hit = HitTester(engine).hitTest(58, 45);
      expect(hit, document.byId('t'));
    });

    test('a box is hidden while its anchor is scrolled out of view', () {
      final document = _document(
        '$scroller<div class="box" id="t" style="position-anchor: --a; '
            'top: anchor(bottom); left: anchor(right); width: 10px; '
            'height: 10px"></div><div class="box" id="u" style="'
            'position-anchor: --a; top: anchor(bottom); left: anchor(right); '
            'width: 10px; height: 10px; margin-left: 20px; '
            'position-visibility: always"></div></div>',
        '',
      );
      final engine = document.layout;
      final t = document.byId('t');
      final u = document.byId('u');
      expect(engine.anchorHidden(t), isFalse);
      engine.setScroll(document.byId('sc'), 0, 120);
      expect(engine.anchorHidden(t), isTrue);
      expect(engine.anchorHidden(u), isFalse);
      engine.setScroll(document.byId('sc'), 0, 60);
      expect(engine.anchorHidden(t), isFalse);
    });

    test('no-overflow hides a box that overflows in every position', () {
      final document = _document(
        _page(
          'left: 100px; top: 170px',
          'top: anchor(bottom); left: anchor(left); width: 10px; '
              'height: 30px; position-visibility: no-overflow',
          more:
              '<div id="u" style="position: absolute; position-anchor: --a; '
              'top: anchor(bottom); left: anchor(right); width: 10px; '
              'height: 30px"></div><div id="v" style="position: absolute; '
              'position-anchor: --a; bottom: anchor(top); left: anchor(left); '
              'width: 10px; height: 30px; position-visibility: no-overflow">'
              '</div>',
        ),
        '',
      );
      final engine = document.layout;
      expect(engine.anchorHidden(document.byId('t')), isTrue);
      expect(engine.anchorHidden(document.byId('u')), isFalse);
      expect(engine.anchorHidden(document.byId('v')), isFalse);
      expect(HitTester(engine).hitTest(105, 195), document.byId('cb'));
    });
  });
}
