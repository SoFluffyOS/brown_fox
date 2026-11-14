import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline box that holds a float among its text is measured by its line
/// fragments alone, as Chrome measures it: a link around a floated picture
/// and its caption is as wide and tall as the caption's text, not the
/// picture (probes t1120 p0, t1127 a0 / b0).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String inner) =>
      '<!doctype html><style>body{margin:0;font:10px/20px Ahem}'
      '.f{float:left;width:40px;height:30px}</style>'
      '<div style="width:300px">$inner</div>';

  void expectOne(List<Rect> rects, Rect want) {
    expect(rects, hasLength(1));
    final rect = rects.single;
    expect(
      [rect.left, rect.top, rect.right, rect.bottom],
      [
        closeTo(want.left, 0.01),
        closeTo(want.top, 0.01),
        closeTo(want.right, 0.01),
        closeTo(want.bottom, 0.01),
      ],
    );
  }

  test('a float among the text of an inline stays out of its rects', () {
    final doc = layoutHtml(
      page(
        '<a id="a" href="#" style="background:red">ab '
        '<span class="f"></span>cd</a> after',
      ),
    );
    // The float stands at the start of the line, the text past it.
    expectOne(
      ClientRects(doc.layout).of(doc.byId('a')),
      const Rect.fromLTRB(40, 5, 90, 15),
    );
  });

  test('so does one nested in an inline inside it', () {
    final doc = layoutHtml(
      page(
        '<span id="a" style="border:1px solid">ab<b>c'
        '<span class="f"></span>d</b>e</span>',
      ),
    );
    expectOne(
      ClientRects(doc.layout).of(doc.byId('a')),
      const Rect.fromLTRB(40, 4, 92, 16),
    );
  });
}
