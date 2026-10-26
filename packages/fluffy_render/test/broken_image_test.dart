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
  test('a broken image with alt text is an inline block of its icon and a '
      'line of the text, standing on the text\'s baseline', () {
    final document = _page(
      '<!doctype html><p id="p" style="margin:0">x<img id="i" alt="ab" '
      'src="x"></p>',
    );
    // The 10px line is shorter than the 16px icon beside it: the box is 16
    // tall with its baseline 8 down, as Chrome draws the fallback.
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.top, 0);
    expect(image.width, closeTo(36, 0.001));
    expect(image.height, 16);
    final line = document.layout.borderBoxInDocument(document.byId('p'));
    expect(line.height, 16);
  });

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

  test('in standards mode a broken image with alt text is text whatever its '
      'size', () {
    final document = _page(
      '<!doctype html><p id="p" style="margin:0">'
      '<img alt="ab" src="x" width="49" height="48">'
      '<img alt="cd" src="x" style="width:30px;height:30px"></p>',
    );
    final box = document.layout.borderBoxInDocument(document.byId('p'));
    expect(box.height, lessThan(30));
  });

  test('in quirks mode a broken image with a size keeps it', () {
    final document = _page(
      '<p id="p" style="margin:0"><img alt="ab" src="x" width="49" height="48"></p>',
    );
    final box = document.layout.borderBoxInDocument(document.byId('p'));
    expect(box.height, greaterThanOrEqualTo(48));
  });

  test('a broken image that is a block keeps its size', () {
    final document = _page(
      '<!doctype html><div id="p">'
      '<img alt="ab" src="x" style="display:block;width:40px;height:40px"></div>',
    );
    final box = document.layout.borderBoxInDocument(document.byId('p'));
    expect(box.height, greaterThanOrEqualTo(40));
  });

  test('a no-break space at the edge of alt text stays', () {
    final spaced = _page(
      '<!doctype html><span id="s" style="display:inline-block"><img alt="&nbsp;ab&nbsp;" src="x"></span>',
    );
    final plain = _page(
      '<!doctype html><span id="s" style="display:inline-block"><img alt="ab" src="x"></span>',
    );
    final spacedWidth = spaced.layout
        .borderBoxInDocument(spaced.byId('s'))
        .width;
    final plainWidth = plain.layout.borderBoxInDocument(plain.byId('s')).width;
    expect(spacedWidth - plainWidth, closeTo(20, 1));
  });

  test('a broken image box without alt text is outlined with its icon', () async {
    final document = _page(
      '<!doctype html><img src="x" width="60" height="40" style="display:block">',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    expect(pixels.at(0, 20), 0xFFC0C0C0);
    expect(pixels.at(59, 20), 0xFFC0C0C0);
    expect(pixels.at(30, 30), 0xFFFFFFFF);
    var painted = 0;
    for (var y = 4; y < 16; y++) {
      for (var x = 4; x < 16; x++) {
        if (pixels.at(x, y) != 0xFFFFFFFF) painted++;
      }
    }
    expect(painted, greaterThan(60));
  });

  test('alt text moves to the next line whole, as an inline box does', () {
    final document = _page(
      '<!doctype html><p id="p" style="margin:0;width:100px">'
      'aaaaaaa <img alt="b c" src="x"></p>',
    );
    final runs = document.layout.store.runs[document.byId('p')] ?? const [];
    expect(runs, isNotEmpty);
    final offsets = runs.first.brokenOffsets;
    // Left, top, width and height of the one image.
    expect(offsets, hasLength(4));
    // The icon starts the second line rather than ending the first.
    expect(offsets[0], 0);
    expect(offsets[1], greaterThan(5));
  });

  test('alt text is drawn after the icon', () async {
    final document = _page(
      '<!doctype html><p style="margin:0;color:#ff0000"><img alt="ab" src="x"></p>',
    );
    final pixels = await renderPixels(document, width: 120, height: 40);
    // Ahem draws each glyph a full 10px square after the 16px icon.
    expect(pixels.at(20, 5), 0xFFFF0000);
    expect(pixels.at(34, 5), 0xFFFF0000);
    expect(pixels.at(40, 5), 0xFFFFFFFF);
  });
}
