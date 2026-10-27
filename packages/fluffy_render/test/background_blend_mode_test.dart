import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `background-blend-mode` blends each background image with the layers
/// under it and the background colour, and nothing behind the box.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const square = 'width:60px;height:60px';
  const green = 'linear-gradient(#0f0,#0f0)';
  const red = 'linear-gradient(#f00,#f00)';

  Future<Pixels> render(String html) {
    final doc = layoutHtml(
      html,
      css: 'body { margin: 0; background: #fff }',
    );
    return renderPixels(doc, width: 100, height: 100);
  }

  test('an image multiplies with the background colour', () async {
    final px = await render(
      '<div style="$square;background-color:#f00;background-image:$green;'
      'background-blend-mode:multiply"></div>',
    );
    expect(px.at(30, 30), 0xFF000000);
  });

  test('without a mode the image covers the colour', () async {
    final px = await render(
      '<div style="$square;background-color:#f00;background-image:$green">'
      '</div>',
    );
    expect(px.at(30, 30), 0xFF00FF00);
  });

  test('each layer has its own mode, the list repeating', () async {
    final px = await render(
      '<div style="$square;background-image:$red,$green;'
      'background-color:#00f;background-blend-mode:screen,normal">'
      '</div>',
    );
    // Green covers blue, and the red above it is screened on to it.
    expect(px.at(30, 30), 0xFFFFFF00);
  });

  test('a blend does not reach what is behind the box', () async {
    final px = await render(
      '<div style="$square;background:#f00"></div>'
      '<div style="$square;margin-top:-60px;background-image:$green;'
      'background-blend-mode:multiply"></div>',
    );
    expect(px.at(30, 30), 0xFF00FF00);
  });

  test('normal and names that are none blend nothing', () async {
    final px = await render(
      '<div style="$square;background-color:#f00;background-image:$green;'
      'background-blend-mode:normal,sparkle"></div>',
    );
    expect(px.at(30, 30), 0xFF00FF00);
  });
}
