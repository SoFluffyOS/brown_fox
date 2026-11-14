import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A select shown as a list box lays its options out as rows, each its
// font's normal line height or 1.2em, whichever is more, and a pixel of
// padding below, and stands its bottom on the text bottom of its line, or
// on its first option's baseline in a baseline-aligned flex row, as Chrome
// does (probe t1100). Ahem's normal line is 10px at 10px, so a row is 13
// (12 + 1) and the text stands 8px below the row's top.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'select { margin: 0; font: 10px Ahem; border: 1px solid }'
      ' .m { display: inline-block; width: 4px; height: 4px }';

  FluffyDocument lay(String html) => layoutHtml(
    '<!DOCTYPE html><body style="margin:0;font:20px/20px Ahem">$html',
    css: css,
  );

  List<double> rowOf(FluffyDocument doc, String id) {
    final rects = ClientRects(doc.layout).of(doc.byId(id));
    final box = rects.first;
    return [box.left, box.top, box.width, box.height];
  }

  test('a list box is its rows tall', () {
    final doc = lay(
      '<select id="s" size="3"><option>a</option><option>b</option>'
      '</select>',
    );
    expect(doc.boxOf('s').height, closeTo(3 * 13 + 2, 0.01));
  });

  test('an option is its row of the list box', () {
    final doc = lay(
      '<select id="s" size="3" style="width:50px;padding:4px">'
      '<option id="a">a</option><option id="b">b</option></select>',
    );
    final s = doc.boxOf('s');
    final b = rowOf(doc, 'b');
    expect(b[0], closeTo(s.x + 5, 0.01));
    expect(b[1], closeTo(s.y + 5 + 13, 0.01));
    expect(b[2], closeTo(40, 0.01));
    expect(b[3], closeTo(13, 0.01));
  });

  test('an optgroup is its label row and its options', () {
    final doc = lay(
      '<select id="s" size="5"><option>a</option><optgroup id="g" '
      'label="g"><option id="b">b</option><option>c</option></optgroup>'
      '</select>',
    );
    final s = doc.boxOf('s');
    expect(rowOf(doc, 'g')[1], closeTo(s.y + 1 + 13, 0.01));
    expect(rowOf(doc, 'g')[3], closeTo(3 * 13, 0.01));
    expect(rowOf(doc, 'b')[1], closeTo(s.y + 1 + 2 * 13, 0.01));
  });

  test('a list box stands its bottom on the text bottom of its line', () {
    final doc = lay(
      '<div><span class="m" id="m"></span><select id="s" multiple>'
      '<option>a</option></select></div>',
    );
    final s = doc.boxOf('s');
    // Ahem's descent at 20px is 4px below the baseline.
    expect(s.y + s.height - (doc.boxOf('m').y + 4), closeTo(4, 0.5));
  });

  test('a baseline flex row stands a list box on its first option', () {
    final doc = lay(
      '<div style="display:flex;align-items:baseline"><span class="m" '
      'id="m"></span><select id="s" size="3" style="padding-top:6px">'
      '<option>a</option></select></div>',
    );
    expect(doc.boxOf('m').y + 4 - doc.boxOf('s').y, closeTo(1 + 6 + 8, 0.5));
  });
}
