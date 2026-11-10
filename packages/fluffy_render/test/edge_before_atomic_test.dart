import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box whose content starts with an image or an inline block wraps with
// its start edge: the text engine breaks before any object, so the line
// could end between the box's margin and its image, the margin left at
// the end of the line before and the box at the very start of the next,
// which a centred line then counted too (icon links in a list, 12px off
// centre in probe t463).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a box starting with an inline block wraps with its start edge', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:100px">xxxxxxx '
      '<span id="s" style="margin:0 20px"><b id="b" '
      'style="display:inline-block;width:30px;height:10px"></b>yy</span>'
      '</div>',
    );
    final rects = ClientRects(doc.layout);
    final box = rects.of(doc.byId('b')).single;
    // "xxxxxxx " leaves 20: the margin and the box go to the next line.
    expect(box.top, closeTo(10, 0.01));
    expect(box.left, closeTo(20, 0.01));
  });
}
