import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The breaks beside an atomic box follow the white-space of the box it is
// in: in a span that wraps again inside a nowrap one, lines break between
// its images, as Chrome breaks them. Kept by the outer nowrap scope, the
// images all moved to the next line together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('images in a wrapping span inside a nowrap one may break apart', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<style>b{display:inline-block;width:30px;height:10px}</style>'
      '<div style="width:200px"><span style="white-space:nowrap">aa '
      '<span style="white-space:normal">xx <b id="m"></b><b></b><b></b>'
      '<b></b><b></b><b id="s"></b></span></span></div>',
    );
    final rects = ClientRects(doc.layout);
    final first = rects.of(doc.byId('m')).single;
    final last = rects.of(doc.byId('s')).single;
    // "aa xx " is 60 wide: four boxes fit beside it, the rest wrap.
    expect(first.top, 0);
    expect(first.left, closeTo(60, 0.01));
    expect(last.top, greaterThan(first.bottom - 0.01));
  });
}
