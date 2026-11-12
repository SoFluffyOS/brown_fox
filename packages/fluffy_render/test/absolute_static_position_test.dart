import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolute box in a grid container stands in its grid area: where the
// grid places it, the area its lines give, an auto line at the padding
// edge; where something else places it, the grid's content box, aligned by
// justify-self and align-self, as Chrome has it (page t760). The grid is
// 300 by 60 inside 10px and 5px of padding and a 2px border, with columns
// of 100px and rows of 20px; the boxes are 30 by 10. In a flex container
// the cross axis of one that wraps in reverse starts at the bottom.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const grid =
      'display:grid;width:300px;height:60px;padding:5px 10px;'
      'border:2px solid;grid-template-columns:100px 100px;'
      'grid-template-rows:20px 20px';
  const box = 'position:absolute;width:30px;height:10px';

  FluffyDocument page(String html) => layoutHtml(
    '<!DOCTYPE html>$html',
    css: 'body { margin: 0 }',
    width: 600,
    height: 400,
  );

  Rect at(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id));

  test('with no lines it stands in the padding box', () {
    final doc = page(
      '<div style="position:relative;$grid;justify-items:center;'
      'align-items:end"><div id="a" style="$box"></div></div>',
    );
    expect(at(doc, 'a').topLeft, const Offset(147, 62));
  });

  test('its lines give its area, an auto end at the padding edge', () {
    final doc = page(
      '<div style="position:relative;$grid"><div id="a" style="$box;'
      'grid-column:2;grid-row:2;justify-self:end;align-self:center"></div>'
      '</div>',
    );
    expect(at(doc, 'a').topLeft, const Offset(292, 44.5));
  });

  test('the area holds a box placed by its insets', () {
    final doc = page(
      '<div style="position:relative;$grid"><div id="a" style="'
      'position:absolute;grid-column:2/3;grid-row:2;inset:0"></div></div>',
    );
    expect(at(doc, 'a'), const Rect.fromLTWH(112, 27, 100, 45));
  });

  test('a grid that does not hold it aligns it in its content box', () {
    final doc = page(
      '<div style="position:relative"><div style="$grid;'
      'justify-items:end;align-items:end"><div id="a" style="$box"></div>'
      '</div></div>',
    );
    expect(at(doc, 'a').topLeft, const Offset(282, 57));
  });

  test('a flex container that wraps in reverse starts it at the bottom', () {
    final doc = page(
      '<div style="position:relative;display:flex;flex-wrap:wrap-reverse;'
      'width:300px;height:60px;padding:5px 10px;border:2px solid">'
      '<div id="a" style="$box"></div></div>',
    );
    expect(at(doc, 'a').topLeft, const Offset(12, 57));
  });
}
