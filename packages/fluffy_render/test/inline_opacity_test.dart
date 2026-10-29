import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// How many pixels in the rows [top] to [bottom] are not white.
int _inked(Pixels pixels, int top, int bottom, {int width = 200}) {
  var inked = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = 0; x < width; x++) {
      if (pixels.at(x, y) != 0xFFFFFFFF) inked++;
    }
  }
  return inked;
}

void main() {
  test('an inline box of opacity 0 hides its text, an inline block and a '
      'block in it, as Chrome does', () async {
    final document = layoutHtml(
      '<p style="margin:0;font-size:20px;line-height:20px">'
      '<span style="opacity:0">xx<b>yy</b>'
      '<span style="display:inline-block;width:20px;height:20px;'
      'background:#000"></span></span></p>'
      '<span style="opacity:0"><div style="height:20px;background:#000">'
      '</div><em>zz</em></span>'
      '<p id="shown" style="margin:0;font-size:20px;line-height:20px">'
      'shown</p>',
    );
    final pixels = await renderPixels(document, width: 200, height: 100);
    final shown = document.layout
        .borderBoxInDocument(document.byId('shown'))
        .top
        .floor();
    expect(shown, greaterThan(40));
    expect(_inked(pixels, 0, shown), 0);
    expect(_inked(pixels, shown, shown + 20), greaterThan(0));
  });

  test('an inline box of opacity 0.5 draws its text half covered', () async {
    final document = layoutHtml(
      '<p style="margin:0;font-size:20px;line-height:20px;color:#000">'
      '<span style="opacity:0.5">x</span></p>',
    );
    final pixels = await renderPixels(document, width: 200, height: 40);
    final grey = pixels.at(10, 10) & 0xFF;
    expect(grey, inInclusiveRange(0x70, 0x90));
  });
}
