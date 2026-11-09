import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

double _top(FluffyDocument doc, String id) =>
    doc.layout.borderBoxInDocument(doc.byId(id)).top;

void main() {
  const table =
      '<style>table{border-spacing:0}td{padding:0;height:60px;'
      'font:10px/10px Ahem}i{display:block;height:10px}</style>';

  test('a cell taller than its content puts it in the middle by default, '
      'or where vertical-align says, a set height included', () {
    final doc = layoutHtml(
      '$table<table><tr><td><i id="m"></i></td>'
      '<td style="vertical-align:top"><i id="t"></i></td>'
      '<td style="vertical-align:bottom"><i id="b"></i></td></tr></table>',
    );
    expect(_top(doc, 't'), 0);
    expect(_top(doc, 'm'), 25);
    expect(_top(doc, 'b'), 50);
  });

  test('a row group passes its vertical-align down through its rows', () {
    final doc = layoutHtml(
      '$table<table><tbody style="vertical-align:bottom"><tr>'
      '<td><i id="b"></i></td></tr></tbody></table>',
    );
    expect(_top(doc, 'b'), 50);
  });

  test('cells on the baseline line their first lines up', () {
    final doc = layoutHtml(
      '<style>table{border-spacing:0}td{padding:0;vertical-align:baseline;'
      'line-height:1}</style><table><tr>'
      '<td style="font:10px Ahem"><div id="s">x</div></td>'
      '<td style="font:30px Ahem"><div id="l">x</div></td></tr></table>',
    );
    // Ahem stands 0.8 of its size above the baseline: 24px for the large
    // text, so the small text's top is 24 - 8 down.
    expect(_top(doc, 'l'), 0);
    expect(_top(doc, 's'), 16);
  });

  test('cells aligned sub, super, text-top or by a length stand on the '
      'baseline, as top, middle and bottom are all a cell keeps', () {
    // Chrome lines up the first lines of cells of every other
    // vertical-align, as on the baseline: the infobox cells of the Arabic
    // Wikipedia, `vertical-align: super`, stood at their tops here and their
    // rows were 2px short.
    for (final align in ['super', 'sub', 'text-top', 'text-bottom', '4px']) {
      final doc = layoutHtml(
        '<style>table{border-spacing:0}td{padding:0;vertical-align:$align;'
        'line-height:1}</style><table><tr>'
        '<td style="font:10px Ahem"><div id="s">x</div></td>'
        '<td style="font:30px Ahem"><div id="l">x</div></td></tr></table>',
      );
      expect(_top(doc, 'l'), 0, reason: align);
      expect(_top(doc, 's'), 16, reason: align);
    }
  });
}
