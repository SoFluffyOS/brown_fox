import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Focus rings drawn as Chrome on Linux draws `outline-style: auto`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const dark = 0xFF101010;
  const white = 0xFFFFFFFF;

  Future<Pixels> focused(String html, String id) async {
    final document = layoutHtml(html, width: 100, height: 100);
    InteractionController(document).focusNode(document.byId(id));
    document.pump(100, 100);
    return renderPixels(document, width: 100, height: 100);
  }

  test('a focused box is ringed by a 2px band centred on its edge, its '
      'width whatever outline-width says', () async {
    final pixels = await focused(
      '<div id="d" tabindex="0" style="position:absolute;left:20px;top:20px;'
          'width:40px;height:30px;background:#00f;outline-width:8px"></div>',
      'd',
    );
    // Along the left edge, halfway down: the band covers 19 and 20.
    expect(
      [pixels.at(18, 35), pixels.at(19, 35), pixels.at(20, 35)],
      [white, dark, dark],
    );
    expect(pixels.at(21, 35), 0xFF0000FF);
    expect([pixels.at(59, 35), pixels.at(60, 35)], [dark, dark]);
    expect(pixels.at(61, 35), white);
  });

  test('a ring takes over the outer pixel of a border, and shows a light '
      'edge outside on a dark page', () async {
    final pixels = await focused(
      '<div style="position:absolute;inset:0;background:#000">'
          '<div id="d" tabindex="0" style="position:absolute;left:20px;'
          'top:20px;width:40px;height:30px;border:3px solid #0f0;'
          'outline-color:#f00"></div></div>',
      'd',
    );
    // The band is centred a pixel inside: on 20 and 21, the white edge on
    // 22... is outside, on 19.
    expect([pixels.at(20, 35), pixels.at(21, 35)], [0xFFFF0000, 0xFFFF0000]);
    expect(pixels.at(19, 35), white);
    expect(pixels.at(22, 35), 0xFF00FF00);
  });

  test('each line of a focused inline box is ringed, none covering the '
      'band of another', () async {
    final pixels = await focused(
      '<p style="margin:0;font:10px/10px Ahem;width:40px;position:absolute;'
          'left:10px;top:10px"><span id="s" tabindex="0">aa bb</span></p>',
      's',
    );
    // Two lines of 20px, 10px apart: the first ring's bottom band and the
    // second's top band meet on rows 19 and 20.
    expect([pixels.at(15, 9), pixels.at(15, 10)], [dark, dark]);
    expect([pixels.at(15, 19), pixels.at(15, 20)], [dark, dark]);
    expect([pixels.at(15, 29), pixels.at(15, 30)], [dark, dark]);
  });
}
