import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `overflow: clip` clips what overflows a box without making it a scroll
// container, and so without a formatting context of its own, as Chrome
// lays it out: it does not hold the floats inside it, the margins of its
// first child collapse through its top, it lets the floats before it
// overlap it as a plain block, and a box sized to its content does not
// count it beside those floats. `overflow: hidden` does all of that.
void main() {
  test('a box with overflow clip starts no formatting context', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}'
      '.f{float:left;width:50px;height:50px}.w{width:300px}</style>'
      '<div class="w" id="holds" style="overflow:clip"><div class="f"></div>'
      '</div><div style="clear:both"></div>'
      '<div class="w" id="hidden" style="overflow:hidden"><div class="f">'
      '</div></div>'
      '<div class="w" id="through" style="overflow:clip">'
      '<div style="margin-top:20px;height:10px"></div></div>'
      '<div class="w"><div class="f"></div>'
      '<div id="beside" style="overflow:clip;height:20px"></div></div>'
      '<div style="clear:both"></div>'
      '<span id="sized" style="display:inline-block"><div class="f"></div>'
      '<div style="overflow:clip;width:40px;height:20px"></div></span>',
    );
    double height(String id) =>
        doc.layout.borderBoxInDocument(doc.byId(id)).height;
    double left(String id) => doc.layout.borderBoxInDocument(doc.byId(id)).left;
    double width(String id) =>
        doc.layout.borderBoxInDocument(doc.byId(id)).width;
    double top(String id) => doc.layout.borderBoxInDocument(doc.byId(id)).top;
    expect(height('holds'), 0);
    expect(height('hidden'), 50);
    // The child's 20px margin collapses through the box's top.
    expect(height('through'), 10);
    expect(top('through'), top('hidden') + 50 + 20);
    expect(left('beside'), 0);
    expect(width('beside'), 300);
    expect(width('sized'), 50);
  });
}
