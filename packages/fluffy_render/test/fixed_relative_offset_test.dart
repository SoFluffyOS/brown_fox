import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _box(FluffyDocument page, String id) =>
    ClientRects(page.layout).of(page.byId(id)).first;

/// A fixed box is placed against its containing block alone: the relative
/// offsets of the positioned boxes between them do not move it along an axis
/// it has an inset on, as in Chrome (probes t944, t946); at its static
/// position it still stands where they moved its place in the flow.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const moved = 'position:relative;left:20px;top:20px;width:100px;height:50px';
  const fixed = 'position:fixed;width:30px;height:20px';

  test('against the viewport', () {
    final page = layoutHtml(
      '<div style="margin:30px"><div style="$moved"><div id="f" '
      'style="$fixed;left:10px;top:10px"></div><div id="g" style="$fixed;'
      'right:0;bottom:0"></div></div></div>',
      css: 'body { margin: 0 }',
      width: 400,
      height: 300,
    );
    expect(_box(page, 'f'), const ui.Rect.fromLTWH(10, 10, 30, 20));
    expect(_box(page, 'g'), const ui.Rect.fromLTWH(370, 280, 30, 20));
  });

  test('against a transformed box', () {
    final page = layoutHtml(
      '<div id="t" style="transform:translate(0);margin:30px;height:200px">'
      '<div style="$moved"><div style="$moved"><div id="f" '
      'style="$fixed;left:10px;top:10px"></div></div></div></div>',
      css: 'body { margin: 0 }',
      width: 400,
      height: 300,
    );
    final outer = _box(page, 't');
    expect(_box(page, 'f').topLeft, outer.topLeft.translate(10, 10));
  });

  test('at its static position it follows the offsets', () {
    final page = layoutHtml(
      '<div style="margin:30px"><div id="r" style="$moved"><div id="f" '
      'style="$fixed"></div></div></div>',
      css: 'body { margin: 0 }',
      width: 400,
      height: 300,
    );
    expect(_box(page, 'f').topLeft, _box(page, 'r').topLeft);
  });
}
