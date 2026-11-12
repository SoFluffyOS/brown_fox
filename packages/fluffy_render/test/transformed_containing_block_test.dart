import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box with a transform, a filter, will-change of one of them or paint
// containment is the containing block of the absolute and fixed boxes inside
// it, as a positioned box is, as in Chrome (checked with page t755). The box
// stands 50px down and 30px in, 300 by 80.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument page(String boxStyle, String inner) => layoutHtml(
    '<!DOCTYPE html><div style="height:50px"></div>'
    '<div style="margin-left:30px;width:300px;height:80px;$boxStyle">'
    '$inner</div>',
    css: 'body { margin: 0 }',
    width: 600,
    height: 400,
  );

  Rect box(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id));

  const fixed =
      '<div id="f" style="position:fixed;top:5px;left:7px;'
      'width:40px;height:10px"></div>';

  test('a filter holds a fixed box', () {
    final doc = page('filter:blur(0)', fixed);
    expect(box(doc, 'f').topLeft, const Offset(37, 55));
  });

  test('will-change: transform holds an absolute box', () {
    final doc = page(
      'will-change:transform',
      '<div id="a" style="position:absolute;right:0;bottom:0;width:10px;'
          'height:10px"></div>',
    );
    expect(box(doc, 'a').topLeft, const Offset(320, 120));
  });

  test('paint containment sizes a fixed box by percentages of it', () {
    final doc = page(
      'contain:paint',
      '<div id="f" style="position:fixed;top:0;left:0;width:50%;height:50%">'
          '</div>',
    );
    expect(box(doc, 'f'), const Rect.fromLTWH(30, 50, 150, 40));
  });

  test('a fixed box with none of them stays on the viewport', () {
    final doc = page('', fixed);
    expect(box(doc, 'f').topLeft, const Offset(7, 5));
  });
}
