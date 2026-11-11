import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome makes up a bold face only when the face it matches is lighter than
// 600. Text heavier than a font's heaviest face, when that face is bold, is
// drawn in that face as it is: 900 in a font with a 700 face looks like 700.
// The text engine, asked for 900, emboldened the 700 face, so the text is
// asked for in the weight of that face.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String styleOf(String css, List<double> weights) {
    final fonts = FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    );
    fonts.alias('Web', 'Ahem');
    for (final weight in weights) {
      fonts.declareFace('Web', weight: weight, italic: false);
    }
    final doc = FluffyDocument(fonts: fonts);
    doc.loadString(
      '<!DOCTYPE html><p id="p" style="font-family:Web;$css">x</p>',
    );
    doc.pump(200, 100);
    return doc.layout.text
        .textStyle(doc.layout.style(doc.byId('p')))
        .toString();
  }

  test('text heavier than a bold face is drawn in that face', () {
    expect(styleOf('font-weight:900', [400, 700]), contains('FontWeight.w700'));
    expect(styleOf('font-weight:800', [400, 700]), contains('FontWeight.w700'));
    expect(styleOf('font-weight:900', [400, 600]), contains('FontWeight.w600'));
  });

  test('a font with no bold face is still emboldened', () {
    expect(styleOf('font-weight:900', [400]), contains('FontWeight.w900'));
    expect(styleOf('font-weight:600', [500]), contains('FontWeight.w600'));
  });

  test('weights the faces reach are asked for as they are', () {
    expect(styleOf('font-weight:900', [400, 900]), contains('FontWeight.w900'));
    expect(styleOf('font-weight:600', [400, 700]), contains('FontWeight.w600'));
  });
}
