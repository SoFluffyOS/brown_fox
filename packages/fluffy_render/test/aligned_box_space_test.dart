import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an inline element aligned as a box of its own keeps the space it '
      'ends in when its line goes on, and the spaces after it collapse', () {
    for (final align in ['middle', 'top']) {
      final page = layoutHtml(
        '<div style="font:16px/20px x"><span id=s style="vertical-align:'
        '$align"><a>abc</a> </span> <b id=b>x</b></div>',
      );
      expect(_bounds(page, 's').width, 64, reason: align);
      expect(_bounds(page, 'b').left, 64, reason: align);
    }
  });

  test('one that ends its line drops it', () {
    final page = layoutHtml(
      '<div style="font:16px/20px x"><span id=s style="vertical-align:'
      'middle"><a>abc</a> </span></div>',
    );
    expect(_bounds(page, 's').width, 48);
  });
}
