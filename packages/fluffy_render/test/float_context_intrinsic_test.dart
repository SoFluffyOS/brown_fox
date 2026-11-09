import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

double _width(FluffyDocument doc, String id) =>
    doc.layout.borderBoxInDocument(doc.byId(id)).width;

// A block that starts a formatting context of its own (a flex box, one that
// clips its overflow, a flow root) stands beside the floats before it
// instead of under them, so a box sized to its content is as wide as the
// floats and that block together, as Chrome sizes it. A plain block lets
// the floats overlap it and adds nothing to them. Yonhap's footer, a
// table holding a 1080px float and a 98px flex column, was 1080px wide
// here and Chrome's 1178.
void main() {
  test('a box sized to its content counts the floats beside a block that '
      'starts a formatting context', () {
    const float = '<div style="float:left;width:100px;height:50px"></div>';
    String box(String id, String block) =>
        '<div id="$id" style="display:inline-block;vertical-align:top">'
        '$float$block</div><br>';
    final doc = layoutHtml(
      '<!doctype html><body style="margin:0">'
      '${box('flex', '<div style="display:flex;width:50px;height:20px"></div>')}'
      '${box('clip', '<div style="overflow:hidden;width:50px;height:20px"></div>')}'
      '${box('root', '<div style="display:flow-root;width:50px;height:20px"></div>')}'
      '${box('plain', '<div style="width:50px;height:20px"></div>')}'
      '<div id="table" style="display:table">$float'
      '<div style="display:flex;width:50px;height:20px"></div></div>',
    );
    expect(_width(doc, 'flex'), 150);
    expect(_width(doc, 'clip'), 150);
    expect(_width(doc, 'root'), 150);
    expect(_width(doc, 'plain'), 100);
    expect(_width(doc, 'table'), 150);
  });
}
