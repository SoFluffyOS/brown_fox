import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const behind =
      '<div style="position:relative"><div id="n" '
      'style="position:absolute;left:0;top:0;width:100px;height:100px;'
      'background:#f00;z-index:-1"></div>'
      '<div style="width:50px;height:50px;background:#00f"></div></div>';

  test('a negative z-index paints under in-flow content of the root', () async {
    final doc = layoutHtml(behind, css: 'body { margin: 0 }');
    final px = await renderPixels(doc, width: 120, height: 120);
    expect(px.at(10, 10), 0xFF0000FF);
    expect(px.at(80, 80), 0xFFFF0000);
  });

  test('a negative z-index stays inside its stacking context', () async {
    final doc = layoutHtml(
      '<div style="position:relative;z-index:0;background:#0f0;'
      'width:120px;height:120px">$behind</div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 120, height: 120);
    expect(px.at(10, 10), 0xFF0000FF);
    expect(px.at(80, 80), 0xFFFF0000);
    expect(px.at(110, 110), 0xFF00FF00);
  });

  test('a positive z-index still paints over in-flow content', () async {
    final doc = layoutHtml(
      '<div style="position:relative"><div '
      'style="position:absolute;left:0;top:0;width:100px;height:100px;'
      'background:#f00;z-index:2"></div>'
      '<div style="width:50px;height:50px;background:#00f"></div></div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 120, height: 120);
    expect(px.at(10, 10), 0xFFFF0000);
  });
}
