import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `ch` is the advance of `0` in the element's own font, as Chrome measures
// it, not a fixed share of the font size: Ahem draws every glyph 1em wide,
// so 10ch of 10px Ahem is 100px where a fixed 0.556em made it 55.6px
// (openprops, 20ch of system-ui at 12px: Chrome 137.3, engine 133.4).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ch is the advance of 0 in the element\'s font', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="width:10ch;height:1px"></div>'
      '<div id="b" style="width:calc(5ch + 1px);height:1px"></div>'
      '<div id="c" style="width:max(2ch, 1px);height:1px;font-size:20px">'
      '</div>'
      '<div id="d" style="width:10ch;height:1px;font-weight:bold"></div>',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 51);
    expect(doc.boxOf('c').width, 40);
    expect(doc.boxOf('d').width, 100);
  });

  test('a font size in ch is measured in the parent\'s font', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/1 Ahem">'
      '<div id="a" style="font-size:3ch;width:1em;height:1px"></div>',
    );
    expect(doc.boxOf('a').width, 30);
  });

  test('a grid track in ch is measured in the grid\'s font', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/1 Ahem">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:10ch minmax(0, 3ch) 1fr">'
      '<div id="a">x</div><div id="b">x</div><div>x</div></div>',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 30);
  });

  test('ch is measured again when the page\'s fonts change', () {
    // nextjs sized max-width: 32ch in the fallback font its web font
    // stood in for until it arrived, and kept that: the elements that
    // measured ch were not restyled, and their siblings shared the style.
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/1 Ahem">'
      '<div id="a" style="width:2ch;height:1px"></div>'
      '<div id="b" style="width:2ch;height:1px"></div>',
    );
    expect(doc.boxOf('a').width, 20);
    doc.styles.zeroAdvance = (font) => 15;
    doc.fonts.alias('Arrived', 'Ahem');
    doc.pump(400, 600);
    expect(doc.boxOf('a').width, 30);
    expect(doc.boxOf('b').width, 30);
  });
}
