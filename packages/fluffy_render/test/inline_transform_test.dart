import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// A transform applies to block-level and atomic inline-level boxes only:
/// on an inline box that wraps text, Chrome ignores `transform`, the
/// `translate`, `rotate` and `scale` properties, and the `will-change` and
/// `contain` that would make it a containing block or a stacking context
/// (probes t940, t944, t946, t960). Ahem letters are 10px wide on 10px
/// lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:300px';

  test('an inline box is not moved by its transform properties', () {
    for (final moves in [
      'transform:translateX(50px)',
      'translate:50px 10px',
      'rotate:20deg',
      'scale:2',
    ]) {
      final page = layoutHtml(
        '<div style="$block">XX <span id="s" style="$moves">XXX '
        '<b id="b">XX</b></span></div>',
        css: 'body { margin: 0 }',
      );
      final span = _bounds(page, 's');
      expect(span.left, closeTo(30, 0.01), reason: moves);
      expect(span.top, closeTo(0, 0.01), reason: moves);
      expect(span.width, closeTo(60, 0.01), reason: moves);
      expect(span.height, closeTo(10, 0.01), reason: moves);
      expect(_bounds(page, 'b').left, closeTo(70, 0.01), reason: moves);
    }
  });

  test('nor does it hold the out-of-flow boxes inside it', () {
    for (final holds in [
      'transform:translateX(50px)',
      'rotate:20deg',
      'will-change:transform',
      'contain:paint',
      'contain:layout',
      'perspective:100px',
      'transform-style:preserve-3d',
    ]) {
      final page = layoutHtml(
        '<div style="$block;position:relative;height:100px">XX '
        '<span style="$holds">XXX<span id="f" style="position:fixed;'
        'left:10px;top:10px;width:5px;height:5px"></span><span id="a" '
        'style="position:absolute;right:0;bottom:0;width:5px;height:5px">'
        '</span></span></div>',
        css: 'body { margin: 20px }',
      );
      final fixed = _bounds(page, 'f');
      expect(fixed.left, closeTo(10, 0.01), reason: holds);
      expect(fixed.top, closeTo(10, 0.01), reason: holds);
      final placed = _bounds(page, 'a');
      expect(placed.right, closeTo(320, 0.01), reason: holds);
      expect(placed.bottom, closeTo(120, 0.01), reason: holds);
    }
  });

  test('nor makes a stacking context, as opacity and filter still do', () {
    final page = layoutHtml(
      '<div style="$block">'
      '<span id="t" style="transform:translateX(5px)">X</span>'
      '<span id="w" style="will-change:transform">X</span>'
      '<span id="c" style="contain:paint">X</span>'
      '<span id="o" style="opacity:0.5">X</span>'
      '<span id="f" style="filter:blur(0)">X</span>'
      '<span id="i" style="display:inline-block;transform:scale(2)">X</span>'
      '</div>',
    );
    final engine = page.layout;
    bool stacks(String id) {
      final node = page.byId(id);
      return engine.paintOrder.isStackingContext(node, engine.style(node));
    }

    expect(stacks('t'), isFalse);
    expect(stacks('w'), isFalse);
    expect(stacks('c'), isFalse);
    expect(stacks('o'), isTrue);
    expect(stacks('f'), isTrue);
    expect(stacks('i'), isTrue);
  });

  test('a pointer meets the inline where it is laid out', () {
    final page = layoutHtml(
      '<div id="d" style="$block;height:50px"><span id="s" '
      'style="transform:translateX(150px)">XXXX</span></div>',
      css: 'body { margin: 0 }',
    );
    String hit(double x, double y) {
      final node = HitTester(page.layout).hitTest(x, y);
      return page.layout.arena.attribute(node, Atoms.idAttr) ?? '';
    }

    expect(hit(15, 5), 's');
    expect(hit(165, 5), 'd');
  });

  test('atomic inline boxes are still transformed', () {
    final page = layoutHtml(
      '<div style="$block">XX <span id="b" style="display:inline-block;'
      'transform:translateX(50px)">XX</span> <svg id="i" width="20" '
      'height="10" style="transform:translateX(30px)"></svg></div>',
      css: 'body { margin: 0 }',
    );
    expect(_bounds(page, 'b').left, closeTo(80, 0.01));
    expect(_bounds(page, 'i').left, closeTo(90, 0.01));
  });
}
