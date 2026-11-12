import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `background-repeat` is read per axis and with its `space` and `round`
// keywords, for gradients as for images, as Chrome draws them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const white = 0xFFFFFFFF;

  Future<Pixels> render(String background) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="width:110px;height:60px;'
      'background:$background"></div>',
      css: 'body { margin: 0; background: white }',
      width: 120,
      height: 70,
    ),
    width: 120,
    height: 70,
  );

  const tile = 'linear-gradient(red,red) 0 0/20px 20px';

  test('repeat-x repeats along the line only', () async {
    final pixels = await render('$tile repeat-x');
    expect(pixels.at(90, 10), red);
    expect(pixels.at(10, 40), white);
  });

  test('repeat-y repeats down only', () async {
    final pixels = await render('$tile repeat-y');
    expect(pixels.at(10, 50), red);
    expect(pixels.at(50, 10), white);
  });

  test('two keywords give each axis its own', () async {
    final pixels = await render('$tile no-repeat repeat');
    expect(pixels.at(10, 50), red);
    expect(pixels.at(50, 10), white);
  });

  test('space spreads whole tiles over the box', () async {
    // Four 23px tiles in 110px with 6px between them, from the left edge.
    final pixels = await render(
      'linear-gradient(red,red) 5px 0/23px 23px space no-repeat',
    );
    expect(pixels.at(1, 10), red);
    expect(pixels.at(25, 10), white);
    expect(pixels.at(30, 10), red);
    expect(pixels.at(108, 10), red);
    expect(pixels.at(10, 40), white);
  });

  test('a tile that fits once is placed by its position', () async {
    final pixels = await render(
      'linear-gradient(red,red) 50px 0/60px 23px space no-repeat',
    );
    expect(pixels.at(45, 10), white);
    expect(pixels.at(55, 10), red);
  });

  test('round stretches tiles to fit a whole number', () async {
    // 30px tiles round to four 27.5px ones in 110px: each half red.
    final pixels = await render(
      'linear-gradient(90deg,red 0 50%,white 0) 0 0/30px 20px round',
    );
    expect(pixels.at(5, 10), red);
    expect(pixels.at(14, 10), white);
    expect(pixels.at(28, 10), red);
    expect(pixels.at(42, 10), white);
    expect(pixels.at(42, 50), white);
  });
}
