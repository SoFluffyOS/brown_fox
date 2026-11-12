import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolute box of auto width between a left and a right inset is
// stretched between them and then kept within its min-width and max-width;
// auto margins share what is left, and where it reads from the right the
// left inset gives way, as in Chrome (page t753). The containing block is
// a padding box 440 wide from x 5.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument page(String inner, {String attrs = ''}) => layoutHtml(
    '<!DOCTYPE html><div $attrs style="position:relative;width:400px;'
    'height:200px;padding:10px 20px;border:5px solid">$inner</div>',
    css: 'body { margin: 0 }',
    width: 600,
    height: 400,
  );

  Rect box(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id));

  test('max-width holds a box stretched between its insets', () {
    final doc = page(
      '<div id="a" style="position:absolute;left:0;right:0;top:0;'
      'max-width:100px;height:20px"></div>',
    );
    expect(box(doc, 'a'), const Rect.fromLTWH(5, 5, 100, 20));
  });

  test('min-width widens it past them', () {
    final doc = page(
      '<div id="a" style="position:absolute;left:10px;right:10px;top:0;'
      'min-width:500px;height:20px"></div>',
    );
    expect(box(doc, 'a').width, 500);
  });

  test('auto margins centre the held box', () {
    final doc = page(
      '<div id="a" style="position:absolute;left:0;right:0;top:0;'
      'margin:0 auto;max-width:100px;height:20px"></div>',
    );
    expect(box(doc, 'a').left, 175);
  });

  test('a box that reads from the right keeps to the right inset', () {
    final doc = page(
      '<div id="a" style="position:absolute;left:0;right:0;top:0;'
      'max-width:100px;height:20px"></div>',
      attrs: 'dir="rtl"',
    );
    expect(box(doc, 'a').left, 345);
  });
}
