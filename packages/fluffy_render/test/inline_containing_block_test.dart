import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

List<ui.Rect> _rects(FluffyDocument page, String id) =>
    ClientRects(page.layout).of(page.byId(id));

ui.Rect _bounds(FluffyDocument page, String id) =>
    _rects(page, id).reduce((all, rect) => all.expandToInclude(rect));

void _expectRect(ui.Rect actual, ui.Rect expected) {
  expect(actual.left, closeTo(expected.left, 0.01));
  expect(actual.top, closeTo(expected.top, 0.01));
  expect(actual.right, closeTo(expected.right, 0.01));
  expect(actual.bottom, closeTo(expected.bottom, 0.01));
}

/// An absolutely positioned box inside a relatively positioned inline box is
/// placed against that inline's padding box: from the start of its first
/// fragment to the end of its last, no less than zero wide, as Chrome places
/// it (probes t947, t948). Ahem letters are 10px wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:300px';
  const fill = 'position:absolute;left:0;right:0;top:0;bottom:0';

  test('a box between its insets fills the inline', () {
    final page = layoutHtml(
      '<div style="$block">XX <span id="s" style="position:relative">XXXX'
      '<span id="a" style="$fill"></span></span> XX</div>',
    );
    final span = _bounds(page, 's');
    expect(span.width, closeTo(40, 0.01));
    _expectRect(_bounds(page, 'a'), span);
  });

  test('right, bottom and percentages are measured from the inline', () {
    final page = layoutHtml(
      '<div style="$block">XX <span id="s" style="position:relative">XXXX'
      '<span id="b" style="position:absolute;right:0;bottom:0;width:5px;'
      'height:4px"></span><span id="c" style="position:absolute;left:0;'
      'top:100%;width:50%;height:2px"></span></span> XX</div>',
    );
    final span = _bounds(page, 's');
    final corner = _bounds(page, 'b');
    expect(corner.right, closeTo(span.right, 0.01));
    expect(corner.bottom, closeTo(span.bottom, 0.01));
    final under = _bounds(page, 'c');
    expect(under.left, closeTo(span.left, 0.01));
    expect(under.top, closeTo(span.bottom, 0.01));
    expect(under.width, closeTo(20, 0.01));
  });

  test('a split inline runs from its first fragment to its last', () {
    final page = layoutHtml(
      '<div style="font:10px/10px Ahem;width:100px">XXX <span id="s" '
      'style="position:relative">XX XXXXXXXX<span id="a" style="$fill">'
      '</span></span></div>',
    );
    final pieces = _rects(page, 's');
    expect(pieces, hasLength(2));
    _expectRect(
      _bounds(page, 'a'),
      ui.Rect.fromLTRB(
        pieces.first.left,
        pieces.first.top,
        pieces.last.right,
        pieces.last.bottom,
      ),
    );
  });

  test('and is no less than zero wide when the last ends before', () {
    final page = layoutHtml(
      '<div style="font:10px/10px Ahem;width:100px">XXXXXXX <span id="s" '
      'style="position:relative">XX XXX<span id="a" style="$fill"></span>'
      '</span></div>',
    );
    final pieces = _rects(page, 's');
    expect(pieces, hasLength(2));
    final box = _bounds(page, 'a');
    expect(box.left, closeTo(pieces.first.left, 0.01));
    expect(box.width, 0);
    expect(box.top, closeTo(pieces.first.top, 0.01));
    expect(box.bottom, closeTo(pieces.last.bottom, 0.01));
  });

  test('the inline\'s offset, border and padding are kept', () {
    final page = layoutHtml(
      '<div style="$block">XX <span id="s" style="position:relative;'
      'left:7px;top:3px;padding:0 5px;border:2px solid">XXXX'
      '<span id="a" style="$fill"></span></span> XX</div>',
    );
    final span = _bounds(page, 's');
    _expectRect(_bounds(page, 'a'), span.deflate(2));
  });
}
