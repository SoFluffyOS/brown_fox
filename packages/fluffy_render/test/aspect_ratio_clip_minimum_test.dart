import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box sized by its aspect-ratio grows past the ratio to fit taller
// content through its automatic minimum height, which a scroll container
// does without. `overflow: clip` makes no scroll container, so in Chrome
// a 100px box of ratio 2/1 holding 150px of content is 150px tall with
// overflow clip, and 50px only with overflow hidden or a min-height of 0.
void main() {
  test('a box with an aspect-ratio and overflow clip grows to its content', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}'
      '.r{width:100px;aspect-ratio:2/1}.c{height:150px}</style>'
      '<div class="r" id="clip" style="overflow:clip"><div class="c"></div>'
      '</div>'
      '<div class="r" id="clipx" style="overflow-x:clip"><div class="c">'
      '</div></div>'
      '<div class="r" id="hidden" style="overflow:hidden"><div class="c">'
      '</div></div>'
      '<div class="r" id="zero" style="overflow:clip;min-height:0">'
      '<div class="c"></div></div>',
    );
    double height(String id) =>
        doc.layout.borderBoxInDocument(doc.byId(id)).height;
    expect(height('clip'), 150);
    expect(height('clipx'), 150);
    expect(height('hidden'), 50);
    expect(height('zero'), 50);
  });
}
