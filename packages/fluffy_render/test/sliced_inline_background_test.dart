import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline box broken over lines is one box cut into pieces: its
// background image is laid over the pieces set end to end and each line
// shows its stretch of it, as Chrome draws `box-decoration-break: slice`.
// A cloned box draws the whole image on each line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;

  // Two 40px words of 10px Ahem, one on each 10px line.
  Future<Pixels> render(String more) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="width:50px;font:10px/10px Ahem;'
      'color:transparent"><span style="background:linear-gradient(90deg,'
      'red 50%,blue 50%);$more">aaaa aaaa</span></div>',
      css: 'body { margin: 0; background: white }',
      width: 60,
      height: 30,
    ),
    width: 60,
    height: 30,
  );

  test('a sliced box shows its stretch of one background', () async {
    final pixels = await render('');
    expect(pixels.at(5, 5), red);
    expect(pixels.at(35, 5), red);
    expect(pixels.at(5, 15), blue);
    expect(pixels.at(35, 15), blue);
  });

  test('a cloned box shows the whole background on each line', () async {
    final pixels = await render('box-decoration-break:clone');
    expect(pixels.at(5, 5), red);
    expect(pixels.at(35, 5), blue);
    expect(pixels.at(5, 15), red);
    expect(pixels.at(35, 15), blue);
  });

  test('the background starts inside the border', () async {
    // A 20px left border: the gradient runs over the padding box, 30 to
    // 70, red to its middle at 50.
    final pixels = await renderPixels(
      layoutHtml(
        '<!DOCTYPE html><div style="font:10px/10px Ahem;color:transparent;'
        'padding:10px"><span style="border-left:20px solid transparent;'
        'background:linear-gradient(90deg,red 50%,blue 50%)">aaaa</span>'
        '</div>',
        css: 'body { margin: 0; background: white }',
        width: 80,
        height: 40,
      ),
      width: 80,
      height: 40,
    );
    expect(pixels.at(45, 15), red);
    expect(pixels.at(55, 15), blue);
  });
}
