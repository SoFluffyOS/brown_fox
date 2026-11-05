import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// The RGBA bytes of [image] drawn on white into a [width] by [height] box.
Future<Uint8List> pixels(SvgImage image, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final box = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRect(box, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  image.paint(canvas, box);
  final picture = recorder.endRecording();
  final raster = await picture.toImage(width, height);
  final data = await raster.toByteData();
  picture.dispose();
  raster.dispose();
  return data?.buffer.asUint8List() ?? Uint8List(0);
}

const String _svg = '<svg xmlns="http://www.w3.org/2000/svg"';

/// [source] parsed, once the recording the parse leaves for right after
/// it is made.
Future<SvgImage?> parsed(String source) async {
  final image = SvgImage.parse(source);
  await Future<void>.microtask(() {});
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shapes and groups drawn as they are leave the canvas unsaved', () {
    final shapes = [
      for (var index = 0; index < 40; index++)
        '<rect x="$index" width="1" height="1"/><path d="M0 0h1v1z"/>',
    ].join();
    final image = SvgImage.parse(
      '$_svg viewBox="0 0 40 10"><g fill="red">$shapes</g>'
      '<g transform="translate(1 1)" opacity="0.5"><circle r="2"/></g></svg>',
      record: false,
    );
    if (image == null) fail('no picture');
    final before = SvgRenderer.savedElements;
    final recorder = ui.PictureRecorder();
    image.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 40, 10));
    recorder.endRecording().dispose();
    // The transformed, translucent group alone; each of the 81 others was
    // saved and restored.
    expect(SvgRenderer.savedElements - before, 1);
  });

  test('copies alike drawn by <use> are drawn once and replayed, as the '
      'copies they stand for draw them', () async {
    const star =
        '<path d="M0 0l2 6h-4z"/><path d="M0 6l2-6h-4z" fill="#08f"/>'
        '<circle cx="0" cy="3" r="1"/>';
    final uses = StringBuffer();
    final inline = StringBuffer();
    for (var index = 0; index < 30; index++) {
      final fill = switch (index.isEven) {
        true => 'red',
        false => 'green',
      };
      final x = 4 + (index % 10) * 9;
      final y = 4 + (index ~/ 10) * 10;
      uses.write('<use href="#s" x="$x" y="$y" fill="$fill"/>');
      inline.write(
        '<g transform="translate($x $y)" fill="$fill">'
        '<g transform="scale(1.2)">$star</g></g>',
      );
    }
    final copies = SvgImage.parse(
      '$_svg viewBox="0 0 96 36"><defs><g id="s" transform="scale(1.2)">'
      '$star</g></defs>$uses</svg>',
      record: false,
    );
    final expanded = SvgImage.parse(
      '$_svg viewBox="0 0 96 36">$inline</svg>',
      record: false,
    );
    if (copies == null || expanded == null) fail('no picture');
    final before = SvgRenderer.elementsDrawn;
    final drawn = await pixels(copies, 192, 72);
    // The 30 uses and one copy of each colour; each of the 30 copies drew
    // its group and three shapes before.
    expect(SvgRenderer.elementsDrawn - before, lessThanOrEqualTo(40));
    expect(drawn, await pixels(expanded, 192, 72));
  });

  group('a picture recorded when parsed', () {
    test('one with a viewBox or a size of its own is recorded right after '
        'the parse returns, or by a draw that comes first', () async {
      final drawn = SvgImage.parse(
        '$_svg viewBox="0 0 10 10"><rect width="5" height="5"/></svg>',
      );
      if (drawn == null) fail('no picture');
      expect(drawn.isRecorded, isFalse);
      final recorder = ui.PictureRecorder();
      drawn.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 10, 10));
      recorder.endRecording().dispose();
      expect(drawn.isRecorded, isTrue);
      for (final source in [
        '$_svg viewBox="0 0 10 10"><rect width="5" height="5"/></svg>',
        '$_svg width="10" height="10"><rect width="5" height="5"/></svg>',
        '$_svg viewBox="0 0 40 10"><text y="9">Hi</text></svg>',
      ]) {
        final image = await parsed(source);
        expect(image?.isRecorded, isTrue, reason: source);
      }
    });

    test(
      'its viewBox is read once while the document stays as it is',
      () async {
        final before = SvgRenderer.viewBoxesRead;
        final image = SvgImage.parse(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
          '<path d="M2 2h20v20H2z"/></svg>',
        );
        expect(image, isNotNull);
        if (image == null) return;
        await Future<void>.microtask(() {});
        for (final size in [24, 48, 48]) {
          await pixels(image, size, size);
        }
        expect(SvgRenderer.viewBoxesRead - before, 1);
      },
    );

    test('one laid out in the box it is shown in is not', () async {
      final image = await parsed(
        '$_svg><rect width="50%" height="5"/></svg>',
      );
      expect(image?.isRecorded, isFalse);
    });

    test(
      'one whose drawing reads the resolution it is drawn at is not',
      () async {
        for (final source in [
          '$_svg viewBox="0 0 10 10"><defs><pattern id="p" width="2" '
              'height="2" patternUnits="userSpaceOnUse"><rect width="1" '
              'height="1"/></pattern></defs><rect width="10" height="10" '
              'fill="url(#p)"/></svg>',
          '$_svg viewBox="0 0 10 10"><filter id="f"><feMorphology '
              'radius="1"/></filter><rect width="5" height="5" '
              'filter="url(#f)"/></svg>',
          '$_svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur '
              'stdDeviation="1"/><feOffset dx="1"/></filter><rect width="5" '
              'height="5" filter="url(#f)"/></svg>',
          '$_svg viewBox="0 0 10 10"><rect width="5" height="5" '
              'style="filter: blur(1px)"/></svg>',
        ]) {
          final image = await parsed(source);
          expect(image, isNotNull);
          expect(image?.isRecorded, isFalse, reason: source);
        }
      },
    );

    test('one blurred by a filter, offset or not, is, the blur drawn as a '
        'layer the recording scales', () async {
      for (final source in [
        File('test/data/badge.svg').readAsStringSync(),
        '$_svg viewBox="0 0 10 10"><filter id="f"><feOffset dx="1" '
            'result="o"/><feGaussianBlur in="o" stdDeviation="1 .5"/>'
            '</filter><rect width="5" height="5" filter="url(#f)"/></svg>',
      ]) {
        final image = await parsed(source);
        expect(image?.isRecorded, isTrue, reason: source);
      }
    });

    test('one that shows pictures is not, until they are made if all are '
        'bitmaps', () async {
      final vector = await parsed(
        '$_svg viewBox="0 0 10 10"><image width="10" height="10" '
        'href="data:image/svg+xml,%3Csvg xmlns=%22http://www.w3.org/2000/svg'
        '%22/%3E"/></svg>',
      );
      expect(vector?.isRecorded, isFalse);
      await vector?.loadImages();
      expect(vector?.isRecorded, isFalse);
      final png = base64Encode(
        File('test/data/images/half.png').readAsBytesSync(),
      );
      final source =
          '$_svg viewBox="0 0 10 10"><rect width="10" height="10" '
          'fill="navy"/><image x="2" y="2" width="6" height="6" '
          'href="data:image/png;base64,$png"/></svg>';
      final bitmap = await parsed(source);
      final fromTree = SvgImage.parse(source, record: false);
      if (bitmap == null || fromTree == null) fail('no picture');
      expect(bitmap.isRecorded, isFalse);
      await bitmap.loadImages();
      await fromTree.loadImages();
      expect(bitmap.isRecorded, isTrue);
      for (final size in [10, 37]) {
        expect(
          await pixels(bitmap, size, size),
          await pixels(fromTree, size, size),
        );
      }
    });

    test('a recording dropped is made again when next drawn', () async {
      final image = await parsed(
        '$_svg viewBox="0 0 40 10"><text y="9">Hi</text></svg>',
      );
      if (image == null) fail('no picture');
      image.invalidate();
      expect(image.isRecorded, isFalse);
      await pixels(image, 40, 10);
      expect(image.isRecorded, isTrue);
    });

    test(
      'draws as the picture drawn from its tree, at any size and fit',
      () async {
        final sources = [
          File('test/data/icon.svg').readAsStringSync(),
          File('test/data/badge.svg').readAsStringSync(),
          '$_svg viewBox="0 0 20 10"><filter id="f" color-interpolation-'
              'filters="sRGB"><feOffset dx="1" dy="2"/><feGaussianBlur '
              'stdDeviation=".8 .3"/></filter><filter id="g" '
              'primitiveUnits="objectBoundingBox"><feGaussianBlur '
              'stdDeviation=".05"/></filter><rect x="2" y="2" width="9" '
              'height="5" fill="teal" filter="url(#f)"/><circle cx="15" '
              'cy="5" r="3" filter="url(#g)"/></svg>',
          '$_svg viewBox="-5 -5 20 10" preserveAspectRatio="xMaxYMin slice">'
              '<g opacity="0.5"><circle cx="5" cy="5" r="6" fill="red"/>'
              '<rect x="2" width="50%" height="80%" fill="blue"/></g>'
              '<clipPath id="c"><circle cx="0" cy="0" r="4"/></clipPath>'
              '<rect width="10" height="10" clip-path="url(#c)"/></svg>',
          '$_svg viewBox="0 0 20 10" preserveAspectRatio="none" opacity="0.7">'
              '<mask id="m"><rect width="10" height="10" fill="white"/></mask>'
              '<rect width="20" height="10" fill="green" mask="url(#m)"/>'
              '<use href="#u" x="3"/><rect id="u" width="2" height="2"/></svg>',
          '$_svg width="30" height="20"><rect width="30" height="20" '
              'fill="none" stroke="black" stroke-width="10%"/></svg>',
        ];
        for (final source in sources) {
          final recorded = await parsed(source);
          final fromTree = SvgImage.parse(source, record: false);
          if (recorded == null || fromTree == null) fail('no picture');
          expect(recorded.isRecorded, isTrue, reason: source);
          expect(fromTree.isRecorded, isFalse);
          for (final (width, height) in [(48, 48), (100, 30), (17, 61)]) {
            expect(
              await pixels(recorded, width, height),
              await pixels(fromTree, width, height),
              reason: '$source at $width by $height',
            );
          }
        }
      },
    );
  });
}
