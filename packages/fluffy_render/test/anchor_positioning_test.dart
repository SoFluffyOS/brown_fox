import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
