import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Broken extends ReplacedSizes {
  const _Broken();

  @override
  bool isBroken(int node) => true;
}

FluffyDocument _page(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: const _Broken(),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  document.pump(300, 200);
  return document;
}

void main() {
  test('a broken image with alt text grows its line by its padding', () {
    final plain = _page(
      '<p id="p" style="margin:0"><img alt="ab" src="x"></p>',
    );
    final padded = _page(
      '<p id="p" style="margin:0"><img alt="ab" src="x" style="padding:6px 4px"></p>',
    );
    final plainBox = plain.layout.borderBoxInDocument(plain.byId('p'));
    final paddedBox = padded.layout.borderBoxInDocument(padded.byId('p'));
    expect(paddedBox.height - plainBox.height, closeTo(12, 1.5));
  });

  test('the icon slot is painted before the alt text', () async {
    final document = _page(
      '<p style="margin:0"><img alt="" src="x"><img alt="ab" src="x" style="padding:6px"></p>',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    var painted = 0;
    // The first image has no alt text and no box; the second starts after
    // its 6px padding, so its icon covers x 6..22 and y 6..22.
    for (var y = 8; y < 20; y++) {
      for (var x = 8; x < 20; x++) {
        if (pixels.at(x, y) != 0xFFFFFFFF) painted++;
      }
    }
    expect(painted, greaterThan(60));
  });
}
