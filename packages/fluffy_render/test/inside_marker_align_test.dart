import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside marker stands at the start of its first line wherever the
// line stands: a centred or right-aligned line takes it along, and it
// comes after the line's text-indent, as Chrome sets it in the line.
// Layout already left it room there; it was drawn at the content edge.
// Every Ahem glyph is an em wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0; background: #fff } ol, ul { margin: 0; '
      'padding: 0; width: 200px; font: 16px/20px Ahem; color: #000; '
      'list-style-position: inside }';

  Future<Pixels> render(String list) {
    final doc = layoutHtml(
      '<!DOCTYPE html>$list',
      css: css,
      width: 200,
      height: 20,
    );
    return renderPixels(doc, width: 200, height: 20);
  }

  test('a centred line takes its bullet along', () async {
    final pixels = await render(
      '<ul style="text-align:center"><li>x</li></ul>',
    );
    expect(pixels.inkIn(0, 0, 60, 20), 0);
    expect(pixels.inkIn(60, 0, 100, 20), greaterThan(0));
  });

  test('a right-aligned line takes its number along', () async {
    final pixels = await render(
      '<ol style="text-align:right"><li>x</li></ol>',
    );
    expect(pixels.inkIn(0, 0, 120, 20), 0);
    expect(pixels.inkIn(120, 0, 170, 20), greaterThan(0));
  });

  test('the bullet comes after the text-indent', () async {
    final pixels = await render('<ul style="text-indent:30px"><li>x</li></ul>');
    expect(pixels.inkIn(0, 0, 29, 20), 0);
    expect(pixels.inkIn(29, 0, 40, 20), greaterThan(0));
  });
}
