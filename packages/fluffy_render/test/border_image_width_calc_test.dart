import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `border-image-width` in the shorthand may be a percentage of the border
// image area or a `calc()` of one, written with `var()`s: the tooltip tails
// of a design system fill only the middle of a one-colour border image,
// inset by such widths, so that a strip is all that shows. The shorthand was
// cut at every space and slash, which broke the `calc()`s, and percentages
// were no width at all, so the whole box filled. Chrome's pictures.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const white = 0xFFFFFFFF;

  // A 100px by 40px box at the left of a white page.
  Future<Pixels> render(String declarations) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="width:100px;height:40px;$declarations">'
      '</div>',
      css: 'body { margin: 0; background: white }',
      width: 120,
      height: 60,
    ),
    width: 120,
    height: 60,
  );

  test('calc() widths with var()s leave a strip of the fill', () async {
    // Left 50% - 8px = 42px, right 100% - 50% - 8px = 42px: a 16px strip
    // from x 42 to 58, below a 6px top width, run 10px past the bottom by
    // the outset.
    final pixels = await render(
      '--b:16px;--p:50%;border-image:linear-gradient(red,red) fill 0 / '
      '6px calc(100% - var(--p) - var(--b) / 2) 0 '
      'calc(var(--p) - var(--b) / 2) / 0 0 10px 0',
    );
    expect(pixels.at(50, 20), red);
    expect(pixels.at(50, 45), red);
    expect(pixels.at(50, 3), white);
    expect(pixels.at(38, 20), white);
    expect(pixels.at(62, 20), white);
  });

  test('a percentage width is of the area across its side', () async {
    // Top and bottom 10px + 5% of 40px = 12px; left and right 20% of 100px.
    final pixels = await render(
      'border-image:linear-gradient(red,red) fill 0 / calc(10px + 5%) 20%',
    );
    expect(pixels.at(50, 20), red);
    expect(pixels.at(50, 10), white);
    expect(pixels.at(50, 30), white);
    expect(pixels.at(18, 20), white);
    expect(pixels.at(82, 20), white);
    expect(pixels.at(22, 14), red);
  });

  test('widths that pass the box are scaled down to meet', () async {
    // 80px + 80px across 100px: both scaled to 50px, nothing left between.
    final pixels = await render(
      'border-image:linear-gradient(red,red) fill 0 / 0 80px',
    );
    expect(pixels.at(50, 20), white);
  });
}
