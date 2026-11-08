import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A color function's components may be math functions, as CSS Values 4
// lets any number or percentage be: open-props writes its shadows in
// `hsl(var(--shadow-color) / calc(var(--shadow-strength) + 2%))`, and the
// engine dropped every such color, so the shadows of openprops.dev's cards
// were the faint ones of the layers that had a plain alpha.
void main() {
  int colorOf(String value) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="d" style="height:10px;--s:20%;'
      'background:$value"></div>',
    );
    return doc.styles.styleOf(doc.byId('d')).backgroundColor;
  }

  test('an alpha worked out by calc()', () {
    expect(colorOf('hsl(0 100% 50% / calc(20% + 30%))'), 0x80FF0000);
    expect(colorOf('rgb(0 0 255 / calc(var(--s) + 30%))'), 0x800000FF);
    expect(colorOf('rgb(0 0 255 / calc(0.25 * 2))'), 0x800000FF);
  });

  test('channels worked out by calc(), min() and max()', () {
    expect(colorOf('rgb(calc(200 + 55) 0 min(10, 0))'), 0xFFFF0000);
    expect(colorOf('hsl(calc(60deg * 2) max(50%, 100%) 50%)'), 0xFF00FF00);
  });
}
