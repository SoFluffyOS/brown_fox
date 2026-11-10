import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// The shapes of an `<svg>` with no area still have boxes, measured in its
// user units from its corner: a viewport of no width or height maps no
// viewBox, as Chrome measures it (vue's locale and theme icons, 0x0 svgs
// with a 24-unit viewBox, have 24px paths in Chrome and had none).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a shape in an svg with no area is measured in its user units', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="padding:10px 0 0 20px;height:30px">'
      '<svg id="s" viewBox="0 0 24 24" style="width:0;height:0;'
      'display:block"><path id="p" d="M2 3h10v5H2z"/></svg></div>',
    );
    final rects = ClientRects(doc.layout);
    final svg = rects.of(doc.byId('s')).single;
    expect([svg.left, svg.top, svg.width, svg.height], [20, 10, 0, 0]);
    final path = rects.of(doc.byId('p'));
    expect(path, hasLength(1));
    final box = path.single;
    expect([box.left, box.top, box.width, box.height], [22, 13, 10, 5]);
  });
}
