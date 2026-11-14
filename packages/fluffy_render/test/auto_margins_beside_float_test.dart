import 'dart:ui';

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A box that keeps clear of floats and has an auto margin takes the width
/// it asks of its containing block, percentages included, and its auto
/// margins share the room beside the floats, as Chrome lays it out (probes
/// t1123 t, t1127 q / r / s, t1143).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Rect boxOf(String inner, {String float = 'left'}) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}'
      '.f{float:$float;width:100px;height:40px}</style>'
      '<div style="width:300px"><div class="f"></div>$inner</div>',
    );
    return doc.layout.borderBoxInDocument(doc.byId('x'));
  }

  void expectRect(Rect rect, Rect want) {
    expect(
      [rect.left, rect.top, rect.width, rect.height],
      [
        closeTo(want.left, 0.01),
        closeTo(want.top, 0.01),
        closeTo(want.width, 0.01),
        closeTo(want.height, 0.01),
      ],
    );
  }

  test('a percentage width is of the block, centred in the room', () {
    expectRect(
      boxOf(
        '<div id="x" style="display:flow-root;width:50%;margin:0 auto;'
        'height:20px"></div>',
      ),
      const Rect.fromLTWH(125, 0, 150, 20),
    );
    // Beside a float on the right.
    expectRect(
      boxOf(
        '<div id="x" style="display:flow-root;width:50%;margin:0 auto;'
        'height:20px"></div>',
        float: 'right',
      ),
      const Rect.fromLTWH(25, 0, 150, 20),
    );
  });

  test('one auto margin puts it at the end or the start of the room', () {
    expectRect(
      boxOf(
        '<div id="x" style="overflow:hidden;width:60%;margin-left:auto;'
        'height:20px"></div>',
      ),
      const Rect.fromLTWH(120, 0, 180, 20),
    );
    // A set left margin lying over the float counts for nothing.
    expectRect(
      boxOf(
        '<div id="x" style="display:flow-root;width:50%;'
        'margin:0 auto 0 30px;height:20px"></div>',
      ),
      const Rect.fromLTWH(100, 0, 150, 20),
    );
  });

  test('one that does not fit beside the float goes below it', () {
    expectRect(
      boxOf(
        '<div id="x" style="display:flow-root;width:80%;margin:0 auto;'
        'height:20px"></div>',
      ),
      const Rect.fromLTWH(30, 40, 240, 20),
    );
  });

  test('read from the right, with no auto margin, at the room\'s end', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}</style>'
      '<div dir="rtl" style="width:300px"><div style="float:right;'
      'width:100px;height:40px"></div><canvas id="x" width="150" '
      'height="20" style="display:block"></canvas></div>',
    );
    expectRect(
      doc.layout.borderBoxInDocument(doc.byId('x')),
      const Rect.fromLTWH(50, 0, 150, 20),
    );
  });

  test('a canvas with a percentage max-width', () {
    expectRect(
      boxOf(
        '<canvas id="x" width="300" height="20" style="display:block;'
        'max-width:50%;margin:0 auto"></canvas>',
      ),
      const Rect.fromLTWH(125, 0, 150, 10),
    );
  });
}
