import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

const int green = 0xFF00FF00;
const int white = 0xFFFFFFFF;

String nested(int depth) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
    '${'<g>' * depth}<rect width="50" height="50" fill="#00ff00"/>'
    '${'</g>' * depth}</svg>';

/// Parses and draws [source], and how long that took.
Future<Duration> timed(String source) async {
  final watch = Stopwatch()..start();
  final image = SvgImage.parse(source);
  final recorder = ui.PictureRecorder();
  image?.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 100, 100));
  final picture = recorder.endRecording();
  final raster = await picture.toImage(100, 100);
  raster.dispose();
  picture.dispose();
  return watch.elapsed;
}

void main() {
  test(
    'elements nested hundreds deep are drawn, as Chrome draws them',
    () async {
      final px = await renderSvg(nested(300));
      expect(px.at(25, 25), green);
    },
  );

  test('elements nested deeper than Chrome reads stop the parse instead of '
      'running out of stack', () async {
    final px = await renderSvg(nested(100000));
    expect(px.at(25, 25), white);
  });

  test('copies of copies of a use that stand for millions of elements are '
      'drawn in bounded time', () async {
    final source = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<defs><rect id="a0" width="1" height="1"/>',
    );
    for (var level = 1; level < 24; level++) {
      source.write(
        '<g id="a$level"><use href="#a${level - 1}"/>'
        '<use href="#a${level - 1}" x="0.1"/></g>',
      );
    }
    source.write('</defs><use href="#a23"/></svg>');
    expect(
      await timed(source.toString()),
      lessThan(const Duration(seconds: 5)),
    );
  });

  test(
    'text holding half of a surrogate pair is drawn, not thrown on',
    () async {
      final image = SvgImage.parse(
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
        '<text y="50">a\uD800b</text></svg>',
      );
      final recorder = ui.PictureRecorder();
      image?.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 100, 100));
      recorder.endRecording().dispose();
    },
  );

  test('a filter region past the range of numbers is an error, as Chrome '
      'reads it, not a region of no number', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" '
      'height="100"><feFlood flood-color="#00ff00" x="1e3840"/></filter>'
      '<rect width="100" height="100" filter="url(#f)"/></svg>',
    );
    expect(px.at(25, 25), green);
  });

  test('a data URL whose percent escapes are broken shows no picture, '
      'without an error', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<rect width="100" height="100" fill="#00ff00"/>'
      '<image width="100" height="100" '
      'href="data:image/png;base64,iVBO%zz"/></svg>',
    );
    expect(px.at(25, 25), green);
  });

  test('a data URL whose percent escapes name bytes that are no UTF-8 is '
      'read as those bytes, as Chrome reads it, without an error', () async {
    expect(parseDataUri('data:text/plain,a%C3%20b%zz')?.bytes, [
      0x61, 0xC3, 0x20, 0x62, 0x25, 0x7A, 0x7A, //
    ]);
    expect(parseDataUri('data:,%e2%82%ac€')?.bytes, [
      0xE2, 0x82, 0xAC, 0xE2, 0x82, 0xAC, //
    ]);
    expect(parseDataUri('data:image/png;base64,iVBO%c3RA==')?.bytes, isNull);
    expect(parseDataUri('data:;base64,%51%51%3D%3D')?.bytes, [0x41]);
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<rect width="100" height="100" fill="#00ff00"/>'
      '<image width="100" height="100" '
      'href="data:image/svg+xml;base64,PHN2ZyBpZD0i%c3ZnMSIg"/>'
      '<image width="100" height="100" '
      'href="data:image/svg+xml,%3Csvg%20xmlns=%22a%22%3E%e9"/></svg>',
    );
    expect(px.at(25, 25), green);
  });

  test('a filtered text path along a path with no length shows nothing, '
      'without a box of no number', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<rect width="100" height="100" fill="#00ff00"/>'
      '<filter id="f"><feGaussianBlur stdDeviation="4"/></filter>'
      '<path id="p" d="M x"/>'
      '<text font-size="24"><textPath href="#p" filter="url(#f)">Some text'
      '</textPath></text></svg>',
    );
    expect(px.at(25, 25), green);
  });

  test('a filter region far longer than it is wide is drawn at a resolution '
      'an image can hold, instead of failing to draw', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '<filter id="f" x="0" y="0" width="200">'
      '<feDropShadow dx="10%" dy="20%" stdDeviation="6"/></filter>'
      '<rect width="100" height="100" fill="#00ff00" filter="url(#f)"/>'
      '</svg>',
    );
    expect(px.at(25, 25), green);
  });

  test('a number past the range of a float ends path data and voids a '
      'gradientTransform, as Chrome reads them', () async {
    const gradient =
        '<linearGradient id="g" gradientTransform="translate(27.1e999 7)">'
        '<stop offset="0" stop-color="#00ff00"/>'
        '<stop offset="1" stop-color="#00ff00"/></linearGradient>'
        '<linearGradient id="r"><stop offset="0" stop-color="#ff0000"/>'
        '<stop offset="1" stop-color="#ff0000"/></linearGradient>';
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
      '$gradient<rect width="100" height="100" fill="url(#g)"/>'
      '<path d="M 0 0 L 100 0 L 100 1e99960 L 0 100 Z" fill="url(#r)"/>'
      '</svg>',
    );
    expect(px.at(25, 75), green);
    expect(px.at(75, 25), green);
  });

  test('text sized or spaced past any number leaves the text engine able to '
      'let its paragraphs go, instead of freezing a hundred-odd paragraphs '
      'later', () async {
    // The spacing taken as a share of an infinite font size is no number:
    // a paragraph keyed by it never equals itself, and the text engine,
    // which lets the oldest of its 128 paragraphs go by looking it up,
    // would look for it forever. Before, this test never ended.
    const sources = [
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
          'font-size="1e3864"><text y="50">Text</text></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
          '<text y="50" font-size="1e3864" word-spacing="1em" '
          'letter-spacing="-1e3864">A b</text></svg>',
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
          '<text y="50" font-size="1e3864" textLength="1e3864">ab</text>'
          '<text y="80" font-size="1e3864" font-variant="small-caps">'
          'ab</text></svg>',
    ];
    for (final source in sources) {
      expect(await timed(source), lessThan(const Duration(seconds: 5)));
    }
    for (var index = 0; index < 300; index++) {
      final paragraph =
          (ui.ParagraphBuilder(ui.ParagraphStyle())
                ..pushStyle(ui.TextStyle(fontSize: 10))
                ..addText('line $index'))
              .build()
            ..layout(const ui.ParagraphConstraints(width: 100));
      expect(paragraph.height, greaterThan(0));
      paragraph.dispose();
    }
  });

  test('font sizes and spacings handed to the text engine are numbers, held '
      'where Chrome holds them', () {
    expect(SvgTextNumbers.fontSize(double.nan), 0);
    expect(SvgTextNumbers.fontSize(double.infinity), 10000);
    expect(SvgTextNumbers.fontSize(-3), 0);
    expect(SvgTextNumbers.fontSize(12), 12);
    expect(SvgTextNumbers.spacing(double.nan), 0);
    expect(SvgTextNumbers.spacing(double.negativeInfinity), -33554432);
    expect(SvgTextNumbers.spacing(-2), -2);
  });
}
