import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a page whose svg filter was drawn before its shaders arrived is '
      'painted again when they do', () async {
    final doc = layoutHtml(
      '<svg width="100" height="100"><filter id="f" x="0" y="0" '
      'width="1" height="1"><feTurbulence baseFrequency="0.05"/></filter>'
      '<rect width="100" height="100" filter="url(#f)"/></svg>',
      width: 120,
      height: 120,
    );
    expect(SvgFilterShaders.isLoaded, isFalse);
    final before = doc.repaintCount;
    await renderPixels(doc, width: 120, height: 120);
    await SvgFilterShaders.load();
    expect(doc.repaintCount, before + 1);
    final px = await renderPixels(doc, width: 120, height: 120);
    expect(px.at(50, 50), isNot(0xFFFFFFFF));
  });
}
