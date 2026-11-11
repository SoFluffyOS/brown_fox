import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// `font-synthesis` says whether the browser may make up a bold or italic
// face a web font lacks: `none` keeps such text in the faces the font has,
// regular and upright, as Chrome draws it, where the text engine made them
// up whatever it said.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String styleOf(String css) {
    final fonts = FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    );
    fonts.alias('Only', 'Ahem');
    fonts.declareFace('Only', weight: 400, italic: false);
    final doc = FluffyDocument(fonts: fonts);
    doc.loadString(
      '<!DOCTYPE html><p id="p" style="font-family:Only;$css">x</p>',
    );
    doc.pump(200, 100);
    return doc.layout.text
        .textStyle(doc.layout.style(doc.byId('p')))
        .toString();
  }

  test('none keeps bold and italic text in the faces the font has', () {
    final none = styleOf(
      'font-weight:bold;font-style:italic;font-synthesis:none',
    );
    expect(none, contains('FontWeight.w400'));
    expect(none, contains('FontStyle.normal'));
  });

  test('weight alone lets bold be made up, not italic', () {
    final weight = styleOf(
      'font-weight:bold;font-style:italic;font-synthesis:weight',
    );
    expect(weight, contains('FontWeight.w700'));
    expect(weight, contains('FontStyle.normal'));
  });

  test('unset, both are made up', () {
    final unset = styleOf('font-weight:bold;font-style:italic');
    expect(unset, contains('FontWeight.w700'));
    expect(unset, contains('FontStyle.italic'));
  });
}
