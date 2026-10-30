import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 100 by 60 box with its left edge at 50 and its top at 20.
const place = 'margin:20px 0 0 50px;width:100px;height:60px';
const fill = 'width:100px;height:60px';

void expectRect(ui.Rect actual, List<double> ltwh) {
  expect(actual.left, closeTo(ltwh[0], 0.05), reason: '$actual');
  expect(actual.top, closeTo(ltwh[1], 0.05), reason: '$actual');
  expect(actual.width, closeTo(ltwh[2], 0.05), reason: '$actual');
  expect(actual.height, closeTo(ltwh[3], 0.05), reason: '$actual');
}

ui.Rect boundsOf(String html) {
  final doc = layoutHtml(html, width: 400, height: 200);
  final rects = ClientRects(doc.layout).of(doc.byId('a'));
  return rects.reduce((all, rect) => all.expandToInclude(rect));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a turned box under its parent\'s perspective is its projected '
      'bounds', () {
    // Left edge 35.36px nearer at 200px: x 57.04, 72.9px tall; the right
    // edge at x 130.04.
    expectRect(
      boundsOf(
        '<div style="$place;perspective:200px">'
        '<div id="a" style="$fill;transform:rotateY(45deg)"></div></div>',
      ),
      [57.04, 13.55, 73.0, 72.9],
    );
  });

  test('rotateY without perspective narrows the bounds', () {
    expectRect(
      boundsOf('<div id="a" style="$place;transform:rotateY(60deg)"></div>'),
      [75, 20, 50, 60],
    );
  });

  test('a box in a shared 3D space moves with its depth', () {
    // translateZ(50px) inside a preserve-3d parent seen from 300px comes
    // nearer and grows by 300 / 250; flat, the parent would drop it.
    final shared = boundsOf(
      '<div style="$place;perspective:300px">'
      '<div style="$fill;transform-style:preserve-3d">'
      '<div id="a" style="$fill;transform:translateZ(50px)"></div>'
      '</div></div>',
    );
    expectRect(shared, [40, 14, 120, 72]);
    final flat = boundsOf(
      '<div style="$place;perspective:300px">'
      '<div style="$fill">'
      '<div id="a" style="$fill;transform:translateZ(50px)"></div>'
      '</div></div>',
    );
    expectRect(flat, [50, 20, 100, 60]);
  });
}
