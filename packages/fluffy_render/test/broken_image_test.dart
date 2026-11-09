import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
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
  test('a broken image with alt text does not shrink to nothing for a '
      'percentage max-width, as a picture would', () {
    final document = _page(
      '<!doctype html><div style="display:inline-block;width:min-content">'
      '<img id="i" alt="ab" src="x" width="50" '
      'style="display:block;max-width:100%"></div>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 50);
  });

  test('a broken block picture given both sizes does not shrink to nothing '
      'for a percentage max-width either', () {
    final document = _page(
      '<!doctype html><div style="display:inline-block;width:min-content">'
      '<img id="i" alt="ab" src="x" width="50" height="40" '
      'style="display:block;max-width:100%"></div>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 50);
  });

  test('the alt text of a picture in a link is underlined as the link '
      'text is, under its spaces too', () async {
    final document = _page(
      '<!doctype html><a href="x" style="color:#0000ff">'
      '<img id="i" alt="a b" src="x"></a>',
    );
    final pixels = await renderPixels(document, width: 300, height: 200);
    final box = document.layout.borderBoxInDocument(document.byId('i'));
    // The space after the icon and the first letter.
    final x = (box.right - 15).round();
    final blue = [
      for (var y = 0; y < box.bottom.ceil() + 4; y++)
        if (pixels.at(x, y) & 0xFFFFFF == 0x0000FF) y,
    ];
    expect(blue, isNotEmpty);
  });

  test('the alt text of a picture in an inline-block link is underlined as '
      'the text of that block is, as Chrome decorates the text it shows for '
      'the picture', () async {
    final document = _page(
      '<!doctype html><a href="x" style="display:inline-block;'
      'color:#0000ff"><img id="i" alt="a b" src="x"></a>',
    );
    final pixels = await renderPixels(document, width: 300, height: 200);
    final box = document.layout.borderBoxInDocument(document.byId('i'));
    final x = (box.right - 15).round();
    final blue = [
      for (var y = 0; y < box.bottom.ceil() + 4; y++)
        if (pixels.at(x, y) & 0xFFFFFF == 0x0000FF) y,
    ];
    expect(blue, isNotEmpty);
  });

  test('the icon and alt text of a picture with rounded corners are cut to '
      'its rounded box, as Chrome clips them', () async {
    final document = _page(
      '<!doctype html><img id="i" alt="aaaaaaaaaa aaaaaaaaaa aaaaaaaaaa" '
      'src="x" style="width:60px;height:60px;border-radius:50%;'
      'font:10px/10px Ahem">',
    );
    final pixels = await renderPixels(document, width: 120, height: 100);
    final box = document.layout.borderBoxInDocument(document.byId('i'));
    // The icon stands in the top left corner, outside the circle.
    final corner = pixels.at(box.left.round() + 2, box.top.round() + 2);
    expect(corner, 0xFFFFFFFF);
  });

  test("the alt text's lines stand a line height apart in the screen's "
      'pixels, as Chrome stacks them', () {
    final document = _page(
      '<!doctype html><img id="i" alt="aaaaa bbbbb" src="x" width="100" '
      'style="display:block;font:13.5px Ahem">',
    );
    double height() =>
        document.layout.borderBoxInDocument(document.byId('i')).height;
    // A line of 13.5px Ahem is 14 tall at scale 1, 13.5 at scale 2.
    expect(height(), closeTo(28, 0.01));
    document.layout.deviceScale = 2;
    document.pump(300, 200);
    expect(height(), closeTo(27, 0.01));
  });

  test('the alt text of a block picture keeps a word wider than the picture '
      'whole, on a line below the icon, as Chrome does', () {
    final document = _page(
      '<!doctype html><img id="i" alt="aaaaaaaaaa bb" src="x" width="50" '
      'style="display:block;font:10px/10px Ahem">',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    // The icon's line, the long word overflowing, then bb.
    expect(image.height, closeTo(16 + 10 + 10, 0.01));
  });

  test('the alt text of a block picture is drawn on the lines it was laid '
      'out in: a word too wide beside the icon below it, kept whole', () async {
    final document = _page(
      '<!doctype html><img alt="aaaaaaaaaa bb" src="x" width="50" '
      'style="display:block;font:10px/10px Ahem">',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    // Nothing beside the icon, the long word from 16 to 26, bb from 26 to 36.
    expect(pixels.at(30, 13), 0xFFFFFFFF);
    expect(pixels.at(40, 20), 0xFF000000);
    expect(pixels.at(15, 30), 0xFF000000);
    expect(pixels.at(15, 38), 0xFFFFFFFF);
  });

  test('the alt text of a picture is drawn in a block that aligns its text '
      'to the right or the centre', () async {
    for (final align in ['right', 'center']) {
      final document = _page(
        '<!doctype html><div style="text-align:$align;font:10px/10px Ahem">'
        '<img alt="ab" src="x"></div>',
      );
      final pixels = await renderPixels(document, width: 300, height: 30);
      var ink = 0;
      for (var x = 0; x < 300; x++) {
        if (pixels.at(x, 5) == 0xFF000000) ink++;
      }
      expect(ink, greaterThanOrEqualTo(18), reason: align);
    }
  });

  test(
    'each line of a block picture\'s alt text is aligned as the '
    'picture aligns its text, in the room beside or below the icon',
    () async {
      final document = _page(
        '<!doctype html><img alt="ab" src="x" style="display:block;'
        'width:200px;height:40px;text-align:center;font:10px/10px Ahem">',
      );
      final pixels = await renderPixels(document, width: 300, height: 60);
      // ab, 20 wide, centred in the 184 beside the icon: from 98 to 118.
      expect(pixels.at(105, 5), 0xFF000000);
      expect(pixels.at(25, 5), 0xFFFFFFFF);
    },
  );

  test('alt text in a line starts right after its icon, its lines aligned '
      'in the room its widest line takes', () async {
    final document = _page(
      '<!doctype html><div style="text-align:center;font:10px/10px Ahem">'
      '<img id="i" alt="&nbsp;ab" src="x"></div>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    final pixels = await renderPixels(document, width: 300, height: 30);
    final y = (image.top + image.height / 2).round();
    var first = -1;
    for (var x = (image.left + 17).round(); x < 300 && first < 0; x++) {
      if (pixels.at(x, y) == 0xFF000000) first = x;
    }
    // The icon, the no-break space, then ab.
    expect(first, closeTo(image.left + 26, 1));
  });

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

  test('a broken image with alt text and a line height of its own is that '
      'tall, at least the icon, its text centred in it', () {
    final document = _page(
      '<!doctype html><div style="font:10px/10px Ahem">'
      '<img id="a" alt="ab" src="x" style="font:10px/30px Ahem">'
      '<img id="b" alt="ab" src="x" style="font:10px/12px Ahem"></div>',
    );
    final tall = document.layout.borderBoxInDocument(document.byId('a'));
    final short = document.layout.borderBoxInDocument(document.byId('b'));
    expect(tall.height, 30);
    expect(short.height, 16);
    // Both stand on their text's baseline: 8 + 10 below the top of the
    // first and 8 + 1 below the top of the second.
    expect(short.top - tall.top, 9);
  });

  test('a broken image with alt text is aligned in its line by its '
      'vertical-align, as any inline block', () {
    // The fallback's text sets its lines in its own 20px line height, so
    // its box is a line tall, its baseline where the line's is (numbers
    // from headless Chrome in a 10px/20px sans-serif).
    final document = _page(
      '<!doctype html><div style="font:10px/20px Ahem">'
      '<p id="pb" style="margin:0">x<img id="b" alt="ab" src="x"></p>'
      '<p id="pt" style="margin:0">x<img id="t" alt="ab" src="x" '
      'style="vertical-align:text-bottom"></p>'
      '<p id="pl" style="margin:0">x<img id="l" alt="ab" src="x" '
      'style="vertical-align:-3px"></p></div>',
    );
    ui.Rect box(String id) =>
        document.layout.borderBoxInDocument(document.byId(id));
    expect(box('b').top - box('pb').top, 0);
    // Its bottom on the bottom of the text, 2 below the baseline, puts its
    // top 5 above the line's, which grows by that.
    expect(box('t').top - box('pt').top, 0);
    expect(box('pt').height, 25);
    // Lowered by 3, the line grows by 3 below.
    expect(box('l').top - box('pl').top, 3);
    expect(box('pl').height, 23);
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

  test('a broken image with no alt attribute and no size is its icon, in a '
      'line, whatever one side or CSS says', () {
    for (final attributes in const [
      '',
      'width="40"',
      'height="40"',
      'style="width:80px"',
    ]) {
      final document = _page(
        '<!doctype html><p id="p" style="margin:0">x<img id="i" src="x" '
        '$attributes></p>',
      );
      final image = document.layout.borderBoxInDocument(document.byId('i'));
      expect(image.width, 16, reason: attributes);
      expect(image.height, 16, reason: attributes);
    }
  });

  test('a broken image with an empty alt and no size takes no room', () {
    final document = _page(
      '<!doctype html><p id="p" style="margin:0">x<img id="i" alt="" '
      'src="x"></p>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 0);
  });

  test('a block-level broken image with no alt attribute and no size is a '
      'block with its icon in it', () {
    final document = _page(
      '<!doctype html><img id="i" src="x" style="display:block">',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    // As wide as the page, as Chrome makes it, and as tall as the icon.
    expect(image.width, 300);
    expect(image.height, 16);
  });

  test('the icon alone has no outline', () async {
    final document = _page('<!doctype html><p style="margin:0"><img src="x">');
    final pixels = await renderPixels(document, width: 60, height: 40);
    var icon = 0;
    var beside = 0;
    for (var y = 0; y < 40; y++) {
      for (var x = 0; x < 60; x++) {
        if (pixels.at(x, y) == 0xFFFFFFFF) continue;
        switch (x < 16) {
          case true:
            icon++;
          case false:
            beside++;
        }
      }
    }
    expect(icon, greaterThan(100));
    expect(beside, 0);
  });

  test('the icon is Chrome\'s own pixels', () async {
    final document = _page('<!doctype html><p style="margin:0"><img src="x">');
    final pixels = await renderPixels(document, width: 60, height: 40);
    expect(pixels.at(0, 0), 0xFFA3A3A3);
    expect(pixels.at(8, 12), 0xFF58AE39);
    expect(pixels.at(1, 1), 0xFFDEE1E7);
  });

  test('an empty alt with a size is an outlined box with its icon', () async {
    final document = _page(
      '<!doctype html><img alt="" src="x" width="50" height="50" '
      'style="display:block">',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    expect(pixels.at(0, 25), 0xFFC0C0C0);
    expect(pixels.at(49, 25), 0xFFC0C0C0);
    expect(pixels.at(30, 40), 0xFFFFFFFF);
  });

  test(
    'a sized broken image smaller than 18px on a side draws nothing',
    () async {
      for (final size in const [
        'width="17" height="40"',
        'width="40" height="17"',
      ]) {
        final document = _page(
          '<!doctype html><img src="x" $size style="display:block">',
        );
        final pixels = await renderPixels(document, width: 60, height: 60);
        expect(pixels.inkIn(0, 0, 60, 60), 0, reason: size);
      }
    },
  );

  test('a sized broken image of 18px on a side has its outline and the icon '
      'cut to it', () async {
    final document = _page(
      '<!doctype html><img src="x" width="18" height="30" '
      'style="display:block">',
    );
    final pixels = await renderPixels(document, width: 60, height: 60);
    expect(pixels.at(0, 15), 0xFFC0C0C0);
    expect(pixels.at(17, 15), 0xFFC0C0C0);
    expect(pixels.at(18, 15), 0xFFFFFFFF);
  });

  test('alt text wraps inside nested shrink-to-fit inline blocks whose '
      'percent padding takes room from it', () {
    final document = _page(
      '<!doctype html><div style="width:250px">'
      '<div id="s" style="display:inline-block;padding:.2em 8%">'
      '<a id="a" href="#" style="display:inline-block">'
      '<img id="i" src="x" alt="&nbsp;[Search www.gnu.org]&nbsp;" '
      'width="30" height="30" style="height:1.7em;width:auto"></a></div></div>',
    );
    final outer = document.layout.borderBoxInDocument(document.byId('s'));
    final link = document.layout.borderBoxInDocument(document.byId('a'));
    expect(outer.width, closeTo(250, 0.01));
    expect(link.width, closeTo(210, 0.01));
    expect(link.height, 20);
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

  test('alt text wraps in a box as wide as its line, whatever size the '
      'picture was given', () {
    final document = _page(
      '<!doctype html><div style="width:100px"><img id="i" '
      'alt="aaaa bbbb cccc dddd" src="x" width="20" height="200"></div>',
    );
    // 16 + 40 on the first line, then "bbbb cccc" and "dddd".
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 100);
    expect(image.height, 30);
  });

  test('alt text in a line keeps within the max-width and min-width of '
      'the picture, as Chrome sizes its box', () {
    final document = _page(
      '<!doctype html><div style="width:100px"><img id="i" '
      'alt="aaaa bbbb cccc dddd" src="x" style="max-width:50%"></div>'
      '<div style="width:100px"><img id="j" alt="ab" src="x" '
      'style="min-width:90px"></div>',
    );
    double widthOf(String id) =>
        document.layout.borderBoxInDocument(document.byId(id)).width;
    expect(widthOf('i'), 50);
    expect(widthOf('j'), 90);
  });

  test('alt text narrower than its line shrinks its box to fit', () {
    final document = _page(
      '<!doctype html><div style="width:200px"><img id="i" alt="ab cd" '
      'src="x"></div>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 66);
    expect(image.height, 16);
  });

  test('a box around alt text can be as narrow as its longest word', () {
    final document = _page(
      '<!doctype html><div id="d" style="width:min-content">'
      '<img alt="aaaa bbbbbb cc" src="x"></div>'
      '<div id="m" style="width:max-content">'
      '<img alt="aaaa bbbbbb cc" src="x"></div>',
    );
    final narrow = document.layout.borderBoxInDocument(document.byId('d'));
    final wide = document.layout.borderBoxInDocument(document.byId('m'));
    expect(narrow.width, 60);
    expect(wide.width, 156);
    // aaaa beside the icon, bbbbbb too wide for the room the icon leaves
    // moved below it, then cc: 16 + 10 + 10, as Chrome floats the icon.
    expect(narrow.height, 36);
  });

  test('a table column holding alt text narrows to its longest word', () {
    final document = _page(
      '<!doctype html><table style="width:300px;border-spacing:0">'
      '<tr><td id="c" style="padding:0"><img alt="aaaa bbbb cccc dddd" '
      'src="x"></td><td style="padding:0">${'x ' * 60}</td></tr></table>',
    );
    final cell = document.layout.borderBoxInDocument(document.byId('c'));
    expect(cell.width, lessThan(150));
  });

  test('a block-level picture shows its icon and alt text inside its box, '
      'wrapped and cut to it', () async {
    final document = _page(
      '<!doctype html><img alt="ab cd ef" src="x" '
      'style="display:block;width:60px;height:15px;color:#ff0000">',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    var icon = 0;
    for (var y = 2; y < 14; y++) {
      for (var x = 2; x < 14; x++) {
        if (pixels.at(x, y) != 0xFFFFFFFF) icon++;
      }
    }
    expect(icon, greaterThan(60));
    expect(pixels.at(20, 5), 0xFFFF0000);
    expect(pixels.at(65, 5), 0xFFFFFFFF);
    // The second line, "cd", stands beside the icon, as its top is above
    // the icon's bottom, and is cut at 15px.
    expect(pixels.at(20, 12), 0xFFFF0000);
    expect(pixels.at(20, 17), 0xFFFFFFFF);
  });

  test('a positioned picture shows its alt text inside its box', () async {
    final document = _page(
      '<!doctype html><div style="position:relative;height:50px">'
      '<img alt="ab" src="x" style="position:absolute;left:10px;top:10px;'
      'width:80px;height:30px;color:#0000ff"></div>',
    );
    final pixels = await renderPixels(document, width: 120, height: 60);
    expect(pixels.at(30, 15), 0xFF0000FF);
    expect(pixels.at(44, 15), 0xFF0000FF);
  });

  test(
    'alt text in a line draws the border of its picture around it',
    () async {
      final document = _page(
        '<!doctype html><p style="margin:0"><img alt="ab" src="x" '
        'style="border:2px solid #00ff00"></p>',
      );
      final pixels = await renderPixels(document, width: 120, height: 40);
      expect(pixels.at(0, 8), 0xFF00FF00);
      expect(pixels.at(38, 8), 0xFF00FF00);
    },
  );

  test('a pointer on alt text in a line finds the picture', () {
    final document = _page(
      '<!doctype html><p style="margin:0"><a href="#"><img id="i" alt="ab" '
      'src="x"></a></p>',
    );
    expect(
      InteractionController(document).hitTest(25, 5, 0),
      document.byId('i'),
    );
  });

  test('a flex item picture with alt text is as big as its icon and text', () {
    final document = _page(
      '<!doctype html><div style="display:flex"><img id="i" alt="ab cd" '
      'src="x"></div>',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect(image.width, 66);
    expect(image.height, 16);
  });

  test('a block picture that did not load takes the room there is, and is as '
      'tall as its icon and text', () {
    final document = _page(
      '<div style="width:100px">'
      '<img id="a" src="x" style="display:block">'
      '<img id="b" src="x" style="display:block;margin:0 5px" alt="">'
      '<img id="c" src="x" style="display:block" alt="ab cd ef gh ij kl">'
      '<img id="d" src="x" style="display:block;padding:4px;border:1px solid">'
      '</div>',
    );
    List<double> size(String id) {
      final box = document.layout.borderBoxInDocument(document.byId(id));
      return [box.width, box.height];
    }

    // Chrome: the width of its container less its margins, and the height
    // of what it holds: the icon, nothing for an empty alt, the wrapped text.
    expect(size('a'), [100, 16]);
    expect(size('b'), [90, 0]);
    expect(size('c'), [100, 20]);
    expect(size('d'), [100, 26]);
  });

  test('a block picture given one size takes the other from what it holds', () {
    final document = _page(
      '<div style="width:100px">'
      '<img id="a" src="x" style="display:block" width="46">'
      '<img id="b" src="x" style="display:block" height="46">'
      '<img id="c" src="x" style="display:block;width:40px">'
      '<img id="d" src="x" style="display:block;height:30px">'
      '</div>',
    );
    List<double> size(String id) {
      final box = document.layout.borderBoxInDocument(document.byId(id));
      return [box.width, box.height];
    }

    expect(size('a'), [46, 16]);
    expect(size('b'), [100, 46]);
    expect(size('c'), [40, 16]);
    expect(size('d'), [100, 30]);
  });

  test('an empty or invalid size attribute gives a broken picture no size', () {
    final document = _page(
      '<div style="width:100px">'
      '<img id="a" src="x" style="display:block;width:100%;height:auto" '
      'width="680" height="" alt="ab">'
      '<img id="b" src="x" style="display:block" width="46" height="x">'
      '<img id="c" src="x" style="display:block" width="" height="">'
      '</div>',
    );
    List<double> size(String id) {
      final box = document.layout.borderBoxInDocument(document.byId(id));
      return [box.width, box.height];
    }

    // Chrome reads neither attribute as a size, as if it were not there.
    expect(size('a'), [100, 16]);
    expect(size('b'), [46, 16]);
    expect(size('c'), [100, 16]);
  });

  test('a sized picture in a line stands on the bottom of its content, the '
      'padding and border below the baseline', () {
    final document = _page(
      '<p id="p" style="margin:0">x<img src="x" width="46" height="46" '
      'style="padding:3px;border:2px solid"></p>'
      '<p id="q" style="margin:0">x<img src="x" width="46" height="46"></p>',
    );
    // 5px of padding and border under the baseline are more than the 2px
    // the text's descent asks, so the line is the box and no more.
    final line = document.layout.borderBoxInDocument(document.byId('p'));
    expect(line.height, 56);
    // With none it stands on the bottom and the descent is added.
    final plain = document.layout.borderBoxInDocument(document.byId('q'));
    expect(plain.height, 48);
  });
  test('a picture in a line shows its alt text whatever its sizes, one '
      'the page makes an inline block keeps them, standing on its text', () {
    final document = _page(
      '<!doctype html><p style="margin:0;font:10px/10px Ahem">'
      '<img id="a" src="x" alt="ab" width="100" height="80"></p>'
      '<p id="p" style="margin:0;font:10px/10px Ahem"><span id="s">x</span>'
      '<img id="b" src="x" alt="ab" width="100" height="80" '
      'style="display:inline-block"></p>',
    );
    final inline = document.layout.borderBoxInDocument(document.byId('a'));
    expect(inline.width, isNot(100));
    final kept = document.layout.borderBoxInDocument(document.byId('b'));
    expect([kept.width, kept.height], [100, 80]);
    // The text beside it stands on the baseline of the alt text at its top,
    // so nothing hangs below the box.
    final line = document.layout.borderBoxInDocument(document.byId('p'));
    expect(line.height, 80);
    final text = document.layout.borderBoxInDocument(document.byId('s'));
    expect(text.top - kept.top, lessThan(20));
  });

  test('a picture in a line with an empty alt and one size stands for '
      'nothing; both sizes keep its box', () {
    final document = _page(
      '<!doctype html><div><img id="a" src="x" alt="" width="50"></div>'
      '<div><img id="b" src="x" alt="" width="50" height="40"></div>',
    );
    List<double> size(String id) {
      final box = document.layout.borderBoxInDocument(document.byId(id));
      return [box.width, box.height];
    }

    expect(size('a'), [0, 0]);
    expect(size('b'), [50, 40]);
  });

  test('a picture takes the width and height of the source it shows, when '
      'the media of that source matches', () {
    final document = _page(
      '<!doctype html><picture><source srcset="a.webp" width="100" '
      'height="80"><img id="a" alt="ab" style="display:inline-block">'
      '</picture><picture><source srcset="a.webp" width="100" height="80" '
      'media="(max-width: 10px)"><img id="b" alt="ab" '
      'style="display:inline-block"></picture>',
    );
    final shown = document.layout.borderBoxInDocument(document.byId('a'));
    expect([shown.width, shown.height], [100, 80]);
    final other = document.layout.borderBoxInDocument(document.byId('b'));
    expect(other.width, isNot(100));
  });

  group('with a web font that arrives late', () {
    const path =
        '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf';
    final available = File(path).existsSync();

    setUpAll(() async {
      if (!available) return;
      final loader = FontLoader('Liberation Serif')
        ..addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      await loader.load();
    });

    test('a broken image\'s alt text is measured again in the font', () {
      final fonts = FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      );
      final document = FluffyDocument(
        fonts: fonts,
        replacedSizes: const _Broken(),
      );
      document.extraSheets.add(
        'html { font: 20px late } body { margin: 0 } '
        'span { display: inline-block }',
      );
      document.loadString(
        '<!doctype html><p style="margin:0"><img id="i" alt="Download" src="x" width="48" '
        'height="48"><span id="w">Download</span></p>',
      );
      document.pump(400, 200);
      double imageWidth() =>
          document.layout.borderBoxInDocument(document.byId('i')).width;
      double textWidth() =>
          document.layout.borderBoxInDocument(document.byId('w')).width;
      expect(imageWidth(), closeTo(16 + textWidth(), 1));
      final fallbackWidth = textWidth();
      fonts.alias('late', 'Liberation Serif');
      document.layout.store.invalidateAll();
      document.arena.markDirtyUp(0, DirtyFlags.layout);
      document.pump(400, 200);
      expect(textWidth(), isNot(closeTo(fallbackWidth, 1)));
      expect(imageWidth(), closeTo(16 + textWidth(), 1));
    }, skip: !available);
  });

  test('a broken block picture whose attributes give both sizes keeps '
      'their ratio where its style sets its height to auto', () {
    final document = _page(
      '<!doctype html><img id="i" alt="ab" src="x" width="200" height="100" '
      'style="display:block;width:100px;height:auto">',
    );
    final image = document.layout.borderBoxInDocument(document.byId('i'));
    expect((image.width, image.height), (100, 50));
  });

  test('a broken picture with rounded corners has its outline and icon cut '
      'to them, as a picture that loaded is', () async {
    // recipetineats rounds its avatar to a circle; the picture did not load
    // and Chrome shows the silver outline only where the circle meets the
    // box, with no icon in the cut-off corner. Here the whole square was
    // outlined, icon and all.
    final document = _page(
      '<!doctype html><style>img{display:block;width:100px;height:100px;'
      'border-radius:100%}</style><img id="i" alt="" src="x">',
    );
    final pixels = await renderPixels(document, width: 300, height: 200);
    bool silver(int x, int y) => pixels.at(x, y) & 0xFFFFFF == 0xC0C0C0;
    // The corner is cut away, the middle of the top edge stays.
    expect(silver(0, 0), isFalse);
    expect(silver(50, 0), isTrue);
  });

  test('a picture that lets its content overflow is not cut to its rounded '
      'corners, as Chrome cuts only a picture that clips it', () async {
    // Chrome's user-agent sheet clips pictures (`overflow: clip`); one set
    // to `overflow: visible` is drawn whole, outline and icon included.
    final document = _page(
      '<!doctype html><style>img{display:block;width:100px;height:100px;'
      'border-radius:100%;overflow:visible}</style><img alt="" src="x">',
    );
    final pixels = await renderPixels(document, width: 300, height: 200);
    expect(pixels.at(0, 0) & 0xFFFFFF, 0xC0C0C0);
  });
}
