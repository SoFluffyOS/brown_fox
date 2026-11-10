import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline block that scrolls or hides its overflow stands on its bottom
// margin edge; one that only clips it (`overflow: clip`) is no scroll
// container and keeps the baseline of its last line, as in Chrome. Lines
// holding such a block were 5px taller here than in Chrome.
void main() {
  test('an inline block with overflow clip stands on its last line', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:16px/20px Ahem}'
      'span{display:inline-block;height:40px;width:50px}</style>'
      '<div id="plain">x<span>ab</span></div>'
      '<div id="clip">x<span style="overflow:clip">ab</span></div>'
      '<div id="clipx">x<span style="overflow-x:clip">ab</span></div>'
      '<div id="hidden">x<span style="overflow:hidden">ab</span></div>',
    );
    double height(String id) =>
        doc.layout.borderBoxInDocument(doc.byId(id)).height;
    expect(height('clip'), height('plain'));
    expect(height('clipx'), height('plain'));
    expect(height('hidden'), greaterThan(height('plain')));
  });
}
