import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Text in a column flex container sits in an anonymous item that the
// container's align-items places across it. Not stretched, the item is as
// wide as its text, so center or flex-end moves the text, as in Chrome;
// it took the container's whole width and left the text at the start.
// In 16px Ahem "xx" is 32px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String css) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div id="c">xx</div>',
      css:
          'body { margin: 0 } #c { display: flex; flex-direction: column; '
          'width: 200px; font: 16px/20px Ahem; color: black; $css }',
      width: 200,
      height: 20,
    ),
    width: 200,
    height: 20,
  );

  test('align-items center centres the text', () async {
    final pixels = await render('align-items: center');
    expect(pixels.inkIn(0, 0, 80, 20), 0);
    expect(pixels.inkIn(84, 2, 116, 18), greaterThan(0));
    expect(pixels.inkIn(120, 0, 200, 20), 0);
  });

  test('align-items flex-end puts the text at the end', () async {
    final pixels = await render('align-items: flex-end');
    expect(pixels.inkIn(0, 0, 164, 20), 0);
    expect(pixels.inkIn(170, 2, 198, 18), greaterThan(0));
  });

  test('a fit-content item leaves text-align no room to move it', () async {
    final pixels = await render('align-items: flex-start; text-align: right');
    expect(pixels.inkIn(2, 2, 30, 18), greaterThan(0));
    expect(pixels.inkIn(40, 0, 200, 20), 0);
  });

  test('stretched, the item is the container wide as before', () async {
    final pixels = await render('text-align: right');
    expect(pixels.inkIn(0, 0, 164, 20), 0);
    expect(pixels.inkIn(170, 2, 198, 18), greaterThan(0));
  });
}
