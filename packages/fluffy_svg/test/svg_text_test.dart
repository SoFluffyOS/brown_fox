import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/engine.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Text falls back to the test font, whose every glyph is a square box one
// em wide standing on the baseline.
String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40" '
    'viewBox="0 0 100 40">$body</svg>';

const int black = 0xFF000000;
const int white = 0xFFFFFFFF;

/// Fonts set as a page sets them, with a line height, which give the
/// font's ascent and descent: the box of text spans the font alone.
final class _LineHeightFonts extends SvgFonts {
  const _LineHeightFonts({this.height = 3});

  final double height;

  @override
  SvgTextStyler stylerFor(AtomTable atoms) =>
      _LineHeightStyler(SvgFonts.platform.stylerFor(atoms), height);
}

final class _LineHeightStyler implements SvgTextStyler {
  _LineHeightStyler(this.inner, this.height);

  final SvgTextStyler inner;
  final double height;

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) =>
      ui.TextStyle(
        color: ui.Color(color),
        fontSize: style.fontSize,
        height: height,
      );

  @override
  void prepareText(String text, ComputedStyle style) {}

  @override
  double xHeight(ComputedStyle style) => inner.xHeight(style);

  // The test font rises 7.5 above its baseline and falls 2.5 below it.
  @override
  ({double ascent, double descent})? fontExtent(ComputedStyle style) =>
      (ascent: style.fontSize * 0.75, descent: style.fontSize * 0.25);

  @override
  ({double ascent, double descent})? fontExtentAt(
    ComputedStyle style,
    double scale,
  ) => fontExtent(style);

  @override
  List<SvgFaceStretch> faces(String text, ComputedStyle style) => const [];
}

/// Fonts that set the second character of every text in a face of its
/// own, twice the size.
final class _FacedFonts extends SvgFonts {
  const _FacedFonts();

  @override
  SvgTextStyler stylerFor(AtomTable atoms) =>
      _FacedStyler(SvgFonts.platform.stylerFor(atoms));
}

final class _FacedStyler implements SvgTextStyler {
  _FacedStyler(this.inner);

  final SvgTextStyler inner;

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) =>
      inner.textStyle(style, color: color);

  @override
  void prepareText(String text, ComputedStyle style) {}

  @override
  double xHeight(ComputedStyle style) => inner.xHeight(style);

  @override
  ({double ascent, double descent})? fontExtent(ComputedStyle style) => null;

  @override
  ({double ascent, double descent})? fontExtentAt(
    ComputedStyle style,
    double scale,
  ) => null;

  @override
  List<SvgFaceStretch> faces(String text, ComputedStyle style) => [
    if (text.length > 1)
      (start: 1, end: 2, style: ui.TextStyle(fontSize: style.fontSize * 2)),
  ];
}

void main() {
  group('svg text', () {
    test('text stands on the baseline its y gives, on the device pixel '
        'nearest it, whatever line height its fonts carry', () async {
      // Set with a line height of 2.9, the text engine's first baseline is
      // 34.8 below the line's top, and it draws the glyphs 0.2 lower, on
      // 35. Drawn at twice the size, a baseline at 20.2 is on device pixel
      // 40.4, nearest to 40, not 41.
      const source =
          '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="80" '
          'viewBox="0 0 100 40">'
          '<text x="10" y="20.2" font-size="16">X</text></svg>';
      final plain = await renderSvg(source, width: 200, height: 80);
      final lined = await renderSvg(
        source,
        width: 200,
        height: 80,
        fonts: const _LineHeightFonts(height: 2.9),
      );
      for (var y = 10; y < 60; y++) {
        expect(lined.at(30, y), plain.at(30, y), reason: 'row $y');
      }
      // The glyph's box rises 24 device pixels and falls 8.
      expect(plain.at(30, 16), black);
      expect(plain.at(30, 47), black);
      expect(plain.at(30, 48), white);
    });

    test('text set in fonts that do not change is shaped once for every '
        'picture that sets the same string in the same style', () async {
      SvgTextLayout.forgetShapes();
      const source =
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40">'
          '<text x="5" y="20" font-size="10" fill="#fff">passing</text>'
          '<text x="5" y="30" font-size="10" fill="#fff">passing</text>'
          '<text x="5" y="10" font-size="12">build</text></svg>';
      final shapedBefore = SvgTextLayout.shaped;
      final builtBefore = SvgTextLayout.paragraphsBuilt;
      final first = await renderSvg(source);
      // One shaping per string and size, and text filled with a colour
      // and spaced as its font spaces it is drawn with the paragraph it
      // was shaped with.
      expect(SvgTextLayout.shaped - shapedBefore, 2);
      expect(SvgTextLayout.paragraphsBuilt - builtBefore, 0);
      final second = await renderSvg(source);
      expect(SvgTextLayout.shaped - shapedBefore, 2);
      expect(SvgTextLayout.paragraphsBuilt - builtBefore, 0);
      for (var y = 0; y < 40; y += 2) {
        for (var x = 0; x < 100; x += 2) {
          expect(second.at(x, y), first.at(x, y));
        }
      }
      // Set in fonts a page may still be loading, it is shaped again.
      const lined = _LineHeightFonts();
      final shapedLined = SvgTextLayout.shaped;
      await renderSvg(source, fonts: lined);
      await renderSvg(source, fonts: lined);
      expect(SvgTextLayout.shaped - shapedLined, 6);
    });

    test('text drawn with the paragraph it was shaped with draws what one '
        'laid out for its fill draws', () async {
      const font = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
      if (!File(font).existsSync()) return;
      final loader = FontLoader('SvgShapedFill')
        ..addFont(
          Future.value(ByteData.sublistView(File(font).readAsBytesSync())),
        );
      await loader.load();
      String source(String fill) =>
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40">'
          '<rect width="100" height="40" fill="#357"/><text x="3.4" y="27.3" '
          'font-family="SvgShapedFill" font-size="19" fill="$fill" '
          'fill-opacity=".9">Wavy 0.3</text></svg>';
      SvgTextLayout.forgetShapes();
      final built = SvgTextLayout.paragraphsBuilt;
      final shapedIn = await renderSvg(source('#fff'), height: 40);
      expect(SvgTextLayout.paragraphsBuilt, built);
      SvgTextLayout.forgetShapes();
      await renderSvg(source('red'), height: 40);
      final laidOut = await renderSvg(source('#fff'), height: 40);
      expect(SvgTextLayout.paragraphsBuilt, built + 1);
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 100; x++) {
          expect(laidOut.at(x, y), shapedIn.at(x, y));
        }
      }
    });

    test('a stream of new strings keeps the text it shaped bounded, the '
        'string drawn last still kept', () async {
      SvgTextLayout.forgetShapes();
      String source(int index) =>
          '<svg xmlns="http://www.w3.org/2000/svg" width="80" height="20">'
          '<text x="2" y="14" font-size="10" fill="#123">v$index</text>'
          '<text x="40" y="14" font-size="10">n$index</text></svg>';
      for (var index = 0; index < 3 * SvgShapeCache.maxParagraphs; index++) {
        SvgImage.parse(source(index))?.paint(
          ui.Canvas(ui.PictureRecorder()),
          const ui.Rect.fromLTWH(0, 0, 80, 20),
        );
        expect(
          SvgShapeCache.keptParagraphs,
          lessThanOrEqualTo(SvgShapeCache.maxParagraphs),
        );
      }
      expect(
        SvgShapeCache.keptParagraphs,
        greaterThan(SvgShapeCache.maxParagraphs ~/ 2),
      );
      final last = source(3 * SvgShapeCache.maxParagraphs - 1);
      final shaped = SvgTextLayout.shaped;
      final built = SvgTextLayout.paragraphsBuilt;
      final first = await renderSvg(last, width: 80, height: 20);
      expect(SvgTextLayout.shaped, shaped);
      expect(SvgTextLayout.paragraphsBuilt, built);
      SvgTextLayout.forgetShapes();
      final again = await renderSvg(last, width: 80, height: 20);
      for (var y = 0; y < 20; y++) {
        for (var x = 0; x < 80; x++) {
          expect(again.at(x, y), first.at(x, y));
        }
      }
    });

    test('a text is laid out once a drawing, though its gradient and its '
        'filter read its box', () async {
      final before = SvgTextLayout.laidOut;
      await renderSvg(
        svg(
          '<linearGradient id="g"><stop offset="0" stop-color="#f00"/>'
          '<stop offset="1" stop-color="#00f"/></linearGradient>'
          '<filter id="f"><feOffset dx="1"/><feGaussianBlur '
          'stdDeviation="1"/></filter>'
          '<text x="5" y="20" font-size="10" fill="url(#g)" '
          'filter="url(#f)">laid</text>',
        ),
      );
      expect(SvgTextLayout.laidOut - before, 1);
    });

    test('a tspan draws its characters through its own opacity, clip, '
        'mask and filter, as Chrome does', () async {
      Future<SvgPixels> draw(String effect, [String defs = '']) => renderSvg(
        svg(
          '$defs<text x="10" y="30" font-size="20">A'
          '<tspan $effect>B</tspan>C</text>',
        ),
        height: 40,
      );
      final plain = await draw('');
      // The test font draws each character as a box an em wide: B covers
      // 30 to 50.
      expect(plain.at(40, 25), black);
      final faded = await draw('opacity="0.5"');
      expect(faded.at(40, 25), isNot(black));
      expect(faded.at(40, 25), isNot(white));
      expect(faded.at(20, 25), black);
      final clipped = await draw(
        'clip-path="url(#c)"',
        '<clipPath id="c"><rect x="0" y="0" width="100" height="22"/>'
            '</clipPath>',
      );
      expect(clipped.at(40, 20), black);
      expect(clipped.at(40, 27), white);
      expect(clipped.at(20, 27), black);
      final masked = await draw(
        'mask="url(#m)"',
        '<mask id="m"><rect x="0" y="0" width="100" height="40" '
            'fill="white" fill-opacity="0.5"/></mask>',
      );
      expect(masked.at(40, 25), isNot(black));
      expect(masked.at(20, 25), black);
      final blurred = await draw(
        'filter="url(#f)"',
        '<filter id="f"><feGaussianBlur stdDeviation="3"/></filter>',
      );
      // Blurred past its box, and lighter at its edge.
      expect(blurred.at(40, 14), isNot(white));
      expect(blurred.at(31, 25), isNot(black));
      expect(blurred.at(20, 25), black);
    });

    test('text-decoration draws its lines along the glyphs, whatever fonts '
        'set the text', () async {
      int below(SvgPixels px) {
        var dark = 0;
        // Under the space between the two boxes.
        for (var y = 18; y < 26; y++) {
          for (var x = 11; x < 19; x++) {
            if (px.at(x, y) != white) dark++;
          }
        }
        return dark;
      }

      final plain = await renderSvg(
        svg('<text y="20" font-size="10">a b</text>'),
        height: 40,
      );
      final underlined = await renderSvg(
        svg(
          '<text y="20" font-size="10" text-decoration="underline">ab</text>',
        ),
        height: 40,
      );
      expect(below(plain), 0);
      expect(below(underlined), greaterThan(4));
    });

    test('characters dx, dy and rotate move are shaped together, kerning '
        'included, as Chrome shapes them; one at an x of its own starts '
        'anew', () async {
      SvgTextLayout.forgetShapes();
      final before = SvgTextLayout.shaped;
      final px = await renderSvg(
        svg(
          '<text x="0" y="20" dx="0 5 5 5" dy="0 0 4" rotate="0 0 0 10" '
          'font-size="10">abcd<tspan x="80">e</tspan></text>',
        ),
        height: 40,
      );
      // One for "abcd", one for "e"; each of the five was shaped alone.
      expect(SvgTextLayout.shaped - before, 2);
      expect(px.at(5, 17), black);
      expect(px.at(20, 17), black);
      // The last angle and the moves down go on to the "e".
      expect(px.at(85, 22), black);
    });

    test('baseline-shift raises characters by the shifts of the elements '
        'holding them, the <text> too', () async {
      final px = await renderSvg(
        svg(
          '<text y="35" font-size="10" baseline-shift="5">a'
          '<tspan baseline-shift="10">b<tspan baseline-shift="50%">c'
          '</tspan></tspan><tspan baseline-shift="baseline">d</tspan></text>',
        ),
        height: 40,
      );
      // Baselines at 30, 20, 15 and 30; a glyph stands 8 above its
      // baseline and 2 below.
      expect(px.at(5, 25), black);
      expect(px.at(5, 34), white);
      expect(px.at(15, 25), white);
      expect(px.at(15, 15), black);
      expect(px.at(25, 10), black);
      expect(px.at(25, 19), white);
      expect(px.at(35, 25), black);
    });

    test('textPath lays characters along the path, each turned with it '
        'and dropped when its middle falls off the end', () async {
      final px = await renderSvg(
        svg(
          '<path id="p" d="M10 0V34"/>'
          '<text font-size="10">'
          '<textPath href="#p" x="50">abcde</textPath></text>',
        ),
        height: 40,
      );
      // Turned a quarter clockwise: each glyph stands 8 to the right of
      // the path and 2 to its left, from 0 down.
      expect(px.at(14, 5), black);
      expect(px.at(14, 25), black);
      expect(px.at(5, 25), white);
      expect(px.at(14, 33), white);
      expect(px.at(55, 3), white);
    });

    test('text after a textPath goes on from the end of the path, as in '
        'Chrome', () async {
      final px = await renderSvg(
        svg(
          '<path id="p" d="M10 30H40"/><text x="0" y="10" font-size="10">'
          '<textPath href="#p">a</textPath>b</text>',
        ),
        height: 40,
      );
      expect(px.at(15, 27), black);
      expect(px.at(45, 27), black);
      expect(px.at(15, 7), white);
      expect(px.at(25, 27), white);
    });

    test('vertical text along a path runs down it, each character turned '
        'so its line follows the path', () async {
      final px = await renderSvg(
        svg(
          '<path id="p" d="M10 20H90"/><text writing-mode="tb" '
          'font-size="10"><textPath href="#p">\u672C\u672C</textPath>'
          '</text>',
        ),
        height: 40,
      );
      // Each upright box turned a quarter back, its line along the path:
      // from 11 to 21 and from 21 to 31, 5 either side of it.
      expect(px.at(15, 20), black);
      expect(px.at(26, 20), black);
      expect(px.at(15, 12), white);
      expect(px.at(15, 28), white);
      expect(px.at(36, 20), white);
    });

    test('a character turned by rotate down a vertical line turns about '
        'where its em would start across a line, as in Chrome', () async {
      final px = await renderSvg(
        svg(
          '<text x="50" y="10" writing-mode="tb" rotate="-90" '
          'font-size="10">\u672C</text>',
        ),
        height: 40,
      );
      // The upright box, 45 to 55 across and 10.8 to 20.8 down, turned a
      // quarter back about (45, 18.8): 37 to 47 across, 8.8 to 18.8 down.
      expect(px.at(42, 14), black);
      expect(px.at(57, 12), white);
    });

    test('right-to-left characters down a vertical line are set as across '
        'one, in their order there, each turned by its own rotate', () async {
      final px = await renderSvg(
        svg(
          '<text x="50" y="0" writing-mode="tb" rotate="45 0" '
          'font-size="10">\u05D0\u05D1</text>',
        ),
        height: 40,
      );
      // Read right to left, the second character comes first down the
      // line, unturned: the edge of its box (the test font draws it as a
      // frame) stands upright, the first's turned below it.
      expect(
        [
          for (final y in [3, 5, 7]) px.at(48, y),
        ],
        [black, black, black],
      );
      expect(px.at(48, 15), white);
    });

    test('vertical text runs down the line, Latin turned on its side on '
        'its central baseline', () async {
      final px = await renderSvg(
        svg('<text x="20" y="0" writing-mode="tb" font-size="10">ab</text>'),
        height: 40,
      );
      expect(px.at(20, 5), black);
      expect(px.at(20, 15), black);
      expect(px.at(12, 5), white);
      expect(px.at(28, 5), white);
      expect(px.at(20, 25), white);
    });

    test('text-anchor start puts the start of the chunk\'s extent where '
        'its first character stood, though dx or dy moved another past '
        'it', () async {
      final px = await renderSvg(
        svg(
          '<text x="10" y="10" dx="0 -20" font-size="10">ab</text>'
          '<text x="60" y="10" dy="0 -20" writing-mode="vertical-rl" '
          'font-size="10">cd</text>',
        ),
        height: 40,
      );
      // b from 10 to 20, a from 20 to 30.
      expect(px.at(5, 7), white);
      expect(px.at(15, 7), black);
      expect(px.at(25, 7), black);
      expect(px.at(35, 7), white);
      // d from 10 to 20, c from 20 to 30.
      expect(px.at(60, 5), white);
      expect(px.at(60, 15), black);
      expect(px.at(60, 25), black);
      expect(px.at(60, 35), white);
    });

    test('em and ex in text positions are of the text\'s own font', () async {
      final px = await renderSvg(
        svg('<text x="1em" y="2em" font-size="10">a</text>'),
        height: 40,
      );
      expect(px.at(15, 17), black);
      expect(px.at(25, 17), white);
    });

    test(
      'a rotate list with a value that is no number is ignored whole',
      () async {
        final px = await renderSvg(
          svg('<text x="10" y="20" rotate="0 45mm" font-size="10">ab</text>'),
          height: 40,
        );
        expect(px.at(15, 17), black);
        expect(px.at(25, 17), black);
      },
    );

    test('a textLength of zero is ignored', () async {
      final px = await renderSvg(
        svg('<text x="10" y="20" textLength="0" font-size="10">ab</text>'),
        height: 40,
      );
      expect(px.at(15, 17), black);
      expect(px.at(25, 17), black);
    });

    for (final (name, fonts) in [
      ('the platform\'s', SvgFonts.platform),
      ('a page\'s, with a line height,', const _LineHeightFonts()),
    ]) {
      test(
        'the box of text set in $name fonts spans the ascent and descent '
        'of its font, as a filter region of the bounding box shows',
        () async {
          final px = await renderSvg(
            svg(
              '<filter id="f" x="0" y="0" width="1" height="1">'
              '<feFlood flood-color="black"/></filter>'
              '<text x="10" y="20" font-size="10" filter="url(#f)">a</text>',
            ),
            height: 40,
            fonts: fonts,
          );
          // The test font rises 8 above the baseline and falls 2 below it.
          expect(px.at(15, 11), white);
          expect(px.at(15, 13), black);
          expect(px.at(15, 21), black);
          expect(px.at(15, 23), white);
        },
      );
    }

    test('a <text> inside another shows nothing', () async {
      final px = await renderSvg(
        svg('<text x="10" y="20" font-size="10"><text>a</text></text>'),
        height: 40,
      );
      expect(px.at(15, 17), white);
    });

    test('textLength spreads the characters to the length', () async {
      final px = await renderSvg(
        svg('<text y="20" font-size="10" textLength="100">ab</text>'),
        height: 40,
      );
      expect(px.at(5, 17), black);
      expect(px.at(50, 17), white);
      expect(px.at(95, 17), black);
    });

    test('textLength on a text and its tspans spreads the text as one line '
        'before x places each chunk, a tspan with its own length moving as '
        'one character, as in Chrome', () async {
      // On one line the six letters and the space stand 10 apart, 70
      // long; the text's 20 more go after a, the space and d, the other
      // letters of a tspan moving with its first, before x puts a and d at
      // 5.
      final px = await renderSvg(
        svg(
          '<text font-size="10" textLength="90"><tspan x="5" y="15" '
          'textLength="30">abc</tspan> <tspan x="5" y="35" textLength="30">'
          'def</tspan></text>',
        ),
        height: 40,
      );
      for (final y in [10, 30]) {
        expect(
          [
            for (final x in [10, 20, 30, 34, 36, 40, 50]) px.at(x, y),
          ],
          [black, white, black, black, black, black, white],
          reason: 'line at $y',
        );
      }
    });

    test('lengthAdjust spacingAndGlyphs stretches the glyphs too', () async {
      final px = await renderSvg(
        svg(
          '<text y="20" font-size="10" textLength="100" '
          'lengthAdjust="spacingAndGlyphs">ab</text>',
        ),
        height: 40,
      );
      expect(px.at(25, 17), black);
      expect(px.at(75, 17), black);
    });

    test('text-anchor centres the chunk textLength gives', () async {
      final px = await renderSvg(
        svg(
          '<text x="50" y="20" font-size="10" text-anchor="middle" '
          'textLength="40">ab</text>',
        ),
        height: 40,
      );
      expect(px.at(25, 17), white);
      expect(px.at(35, 17), black);
      expect(px.at(50, 17), white);
      expect(px.at(65, 17), black);
      expect(px.at(75, 17), white);
    });

    test('a badge: font-size 110 under scale(.1) with textLength', () async {
      final px = await renderSvg(
        svg(
          '<g transform="scale(.1)" font-size="110" text-anchor="middle">'
          '<text x="500" y="200" textLength="600">abc</text></g>',
        ),
        height: 40,
      );
      // 60 wide, centred on 50: from 20 to 80.
      expect(px.at(15, 17), white);
      expect(px.at(25, 17), black);
      expect(px.at(50, 17), black);
      expect(px.at(75, 17), black);
      expect(px.at(85, 17), white);
    });

    test('tspan x and dx place their characters', () async {
      final px = await renderSvg(
        svg(
          '<text y="20" font-size="10">a<tspan x="50">b</tspan>'
          '<tspan dx="20">c</tspan></text>',
        ),
        height: 40,
      );
      expect(px.at(5, 17), black);
      expect(px.at(15, 17), white);
      expect(px.at(55, 17), black);
      expect(px.at(65, 17), white);
      expect(px.at(85, 17), black);
    });

    test('x lists place each character and dy moves down', () async {
      final px = await renderSvg(
        svg('<text x="0 40 80" y="20" dy="0 10" font-size="10">abc</text>'),
        height: 40,
      );
      expect(px.at(5, 17), black);
      expect(px.at(45, 17), white);
      expect(px.at(45, 27), black);
      expect(px.at(85, 27), black);
    });

    test('white space collapses and tspans take their own fill', () async {
      final px = await renderSvg(
        svg(
          '<text y="20" font-size="10">\n  a   <tspan fill="#ff0000">b'
          '</tspan>  </text>',
        ),
        height: 40,
      );
      expect(px.at(5, 17), black);
      expect(px.at(15, 17), white);
      expect(px.at(25, 17), 0xFFFF0000);
    });

    test('a gradient on text is laid in user space', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g" gradientUnits="userSpaceOnUse" x2="100">'
          '<stop offset="0.5" stop-color="#ff0000"/>'
          '<stop offset="0.5" stop-color="#0000ff"/></linearGradient>'
          '<text x="60" y="20" font-size="10" fill="url(#g)">ab</text>',
        ),
        height: 40,
      );
      expect(px.at(65, 17), 0xFF0000FF);
    });

    test('a gradient on a text stroke is laid in user space', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g" gradientUnits="userSpaceOnUse" x2="100">'
          '<stop offset="0.5" stop-color="#ff0000"/>'
          '<stop offset="0.5" stop-color="#0000ff"/></linearGradient>'
          '<text x="60" y="20" font-size="10" fill="none" stroke="url(#g)" '
          'stroke-width="2">ab</text>',
        ),
        height: 40,
      );
      expect(px.at(60, 15), 0xFF0000FF);
    });

    test('right-to-left characters stand where their line sets them, '
        'moved by the dx of every character before them in the text', () async {
      // Hebrew is set right to left: the second letter stands left of the
      // first, from 10 to 20, and its dx of 15 moves it over the first,
      // from 25 to 35; the chunk then starts at its x, 10, and ends at 25.
      final px = await renderSvg(
        svg('<text x="10" y="20" dx="0 15" font-size="10">\u05D0\u05D1</text>'),
        height: 40,
      );
      bool inked(int from, int to) {
        for (var y = 10; y < 24; y++) {
          for (var x = from; x < to; x++) {
            if (px.at(x, y) != white) return true;
          }
        }
        return false;
      }

      expect(inked(10, 16), isTrue);
      expect(inked(19, 25), isTrue);
      expect(inked(26, 60), isFalse);
      expect(inked(0, 9), isFalse);
    });

    test('text set right to left starts at its right, at its x', () async {
      final px = await renderSvg(
        svg('<text x="90" y="20" direction="rtl" font-size="10">ab</text>'),
        height: 40,
      );
      expect(px.at(72, 17), black);
      expect(px.at(88, 17), black);
      expect(px.at(93, 17), white);
      expect(px.at(65, 17), white);
    });

    test('characters moved or turned one by one keep the forms they join '
        'in, as Chrome shapes the line first', () async {
      const font = '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf';
      if (!File(font).existsSync()) return;
      final loader = FontLoader('SvgArabic')
        ..addFont(
          Future.value(ByteData.sublistView(File(font).readAsBytesSync())),
        );
      await loader.load();
      String word(String positions) => svg(
        '<text x="10" y="30" font-family="SvgArabic" font-size="20" '
        '$positions>\u0645\u0631\u062D\u0628\u0627</text>',
      );
      final joined = await renderSvg(word(''), height: 40);
      final moved = await renderSvg(
        word('dx="0 0.001 0.001 0.001 0.001" rotate="0 0.001"'),
        height: 40,
      );
      var differ = 0;
      var inked = 0;
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 100; x++) {
          if (joined.at(x, y) != white) inked++;
          if (!joined.near(x, y, moved.at(x, y), tolerance: 64)) differ++;
        }
      }
      expect(inked, greaterThan(50));
      expect(differ, lessThan(inked ~/ 10));
    });

    test('characters the styler sets in a face of their own are shaped and '
        'drawn in it', () async {
      final px = await renderSvg(
        svg('<text x="10" y="30" font-size="10">ab</text>'),
        height: 40,
        fonts: const _FacedFonts(),
      );
      // The "b" is set twice as large, from 20 to 40, rising 15.
      expect(px.at(25, 18), black);
      expect(px.at(35, 28), black);
      expect(px.at(15, 18), white);
    });

    test(
      'an upright CJK character stands with the top of its ideographic '
      'em at its place, as the vertical origin of CJK fonts has it',
      () async {
        const font = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
        if (!File(font).existsSync()) return;
        final loader = FontLoader('SvgCjk')
          ..addFont(
            Future.value(ByteData.sublistView(File(font).readAsBytesSync())),
          );
        await loader.load();
        final px = await renderSvg(
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
          '<text x="50" y="10" writing-mode="tb" font-family="SvgCjk" '
          'font-size="40">\u65E5</text></svg>',
        );
        var top = -1;
        for (var y = 0; y < 100 && top < 0; y++) {
          for (var x = 0; x < 100; x++) {
            if (px.at(x, y) == white) continue;
            top = y;
            break;
          }
        }
        // The em's top at 10; the ink of 日 starts 0.09 em below it.
        expect(top, inInclusiveRange(12, 14));
      },
    );

    test('text-decoration lines of the elements around the text are drawn '
        'in the paints of the nearest that asks for any, filled and '
        'stroked as its glyphs would be', () async {
      final px = await renderSvg(
        svg(
          '<g text-decoration="underline" fill="#00f">'
          '<text x="10" y="20" font-size="10" fill="#f00">a b</text></g>'
          '<text x="10" y="35" font-size="10" fill="none" stroke="#008000" '
          'stroke-width="2" text-decoration="line-through">a b</text>',
        ),
        height: 40,
      );
      // Under the space: the underline, in the blue of the <g>.
      expect(px.at(25, 21), 0xFF0000FF);
      // The line-through, stroked green, a third of the way up.
      expect(px.near(25, 32, 0xFF008000, tolerance: 40), isTrue);
    });

    test('the text style text is shaped in is made once for each style, for '
        'every picture set in the same fonts', () async {
      const source =
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40">'
          '<text x="5" y="20" font-size="10">passing</text>'
          '<text x="5" y="30" font-size="10" dx="1 1">passing</text></svg>';
      await renderSvg(source);
      final before = platformTextStylesMade;
      await renderSvg(source);
      expect(platformTextStylesMade, before);
    });

    test('a plain text is laid out once for every picture that sets the same '
        'characters at the same positions in the same style', () async {
      SvgTextLayout.forgetShapes();
      const source =
          '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40">'
          '<text x="5" y="20" font-size="10" textLength="40">passing</text>'
          '<text x="5" y="30" font-size="10">pass<tspan>ing</tspan></text>'
          '</svg>';
      final before = SvgTextLayout.laidOut;
      final first = await renderSvg(source);
      expect(SvgTextLayout.laidOut - before, 2);
      final second = await renderSvg(source);
      // The plain one is laid out once; the one holding a tspan again.
      expect(SvgTextLayout.laidOut - before, 3);
      for (var y = 0; y < 40; y += 2) {
        for (var x = 0; x < 100; x += 2) {
          expect(second.at(x, y), first.at(x, y));
        }
      }
    });

    test('a character laid along a path turns by its rotate about the middle '
        'of its advance, as Chrome turns it', () async {
      final px = await renderSvg(
        svg(
          '<path id="p" d="M10 20 H90"/>'
          '<text font-size="10" rotate="90"><textPath href="#p">a</textPath>'
          '</text>',
        ),
        height: 40,
      );
      // The box from 10 to 20 turned a quarter about (15, 20).
      expect(px.at(20, 16), black);
      expect(px.at(14, 24), black);
      expect(px.at(9, 27), white);
    });

    test('small capitals a font lacks are its capitals at 0.7 of the size, '
        'as Chrome synthesizes them', () async {
      final px = await renderSvg(
        svg(
          '<text x="10" y="20" font-size="10" font-variant="small-caps">'
          'Ab</text>',
        ),
        height: 40,
      );
      // "A" from 10 to 20; "b" a capital 7 wide, rising 5.25.
      expect(px.at(15, 14), black);
      expect(px.at(23, 17), black);
      expect(px.at(23, 13), white);
      expect(px.at(28, 17), white);
    });

    test('a tspan set in another writing mode than its text shows nothing, '
        'as in Chrome', () async {
      final px = await renderSvg(
        svg(
          '<text x="10" y="20" font-size="10">a<tspan writing-mode="tb">b'
          '</tspan>c</text>',
        ),
        height: 40,
      );
      expect(px.at(15, 17), black);
      // "c" follows "a" at once.
      expect(px.at(25, 17), black);
      expect(px.at(35, 17), white);
    });

    test('a letter-spaced character of a text shaped as a whole stands at '
        'its place, the spacing after it', () async {
      final px = await renderSvg(
        svg(
          '<text x="10" y="20" letter-spacing="10" font-size="10">'
          'a\u0301</text>',
        ),
        height: 40,
      );
      expect(px.at(11, 17), black);
      expect(px.at(19, 17), black);
      expect(px.at(7, 17), white);
    });

    test('the characters of elements set alike but for their paint are '
        'shaped together, kerned across the elements, as Chrome shapes '
        'them', () async {
      SvgTextLayout.forgetShapes();
      final before = SvgTextLayout.shaped;
      final px = await renderSvg(
        svg(
          '<text x="10" y="20" font-size="10">qj<tspan fill="#f00">kz'
          '</tspan></text>',
        ),
        height: 40,
      );
      expect(SvgTextLayout.shaped - before, 1);
      expect(px.at(15, 17), black);
      expect(px.at(35, 17), 0xFFFF0000);
    });

    test('text in text-rendering geometricPrecision is drawn at its exact '
        'outlines, unhinted, as Chrome draws it', () async {
      const font = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
      if (!File(font).existsSync()) return;
      final loader = FontLoader('SvgHinted')
        ..addFont(
          Future.value(ByteData.sublistView(File(font).readAsBytesSync())),
        );
      await loader.load();
      Future<List<int>> stemTop(String rendering) async {
        final px = await renderSvg(
          svg(
            '<text x="10" y="30" font-family="SvgHinted" font-size="22" '
            'text-rendering="$rendering">l</text>',
          ),
          height: 40,
        );
        // The darkest pixel of each row across the stem, from the top.
        return [
          for (var y = 5; y < 20; y++)
            [for (var x = 8; x < 18; x++) px.at(x, y) & 0xFF].reduce(math.min),
        ];
      }

      // The stem of "l" rises 16.7 pixels: hinted, its top is moved to a
      // whole pixel and its first row is solid; at its outline, the first
      // row is covered 0.7.
      final hinted = (await stemTop('auto')).firstWhere((v) => v < 250);
      final exact = (await stemTop('geometricPrecision')).firstWhere(
        (v) => v < 250,
      );
      expect(hinted, lessThan(40));
      expect(exact, inInclusiveRange(40, 200));
    });
  });
}
