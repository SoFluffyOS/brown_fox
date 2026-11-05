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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a picture recorded when parsed', () {
    test('one with a viewBox or a size of its own is recorded', () {
      for (final source in [
        '$_svg viewBox="0 0 10 10"><rect width="5" height="5"/></svg>',
        '$_svg width="10" height="10"><rect width="5" height="5"/></svg>',
        '$_svg viewBox="0 0 40 10"><text y="9">Hi</text></svg>',
      ]) {
        final image = SvgImage.parse(source);
        expect(image?.isRecorded, isTrue, reason: source);
      }
    });

    test('one laid out in the box it is shown in is not', () {
      final image = SvgImage.parse(
        '$_svg><rect width="50%" height="5"/></svg>',
      );
      expect(image?.isRecorded, isFalse);
    });

    test('one whose drawing reads the resolution it is drawn at is not', () {
      for (final source in [
        '$_svg viewBox="0 0 10 10"><defs><pattern id="p" width="2" '
            'height="2" patternUnits="userSpaceOnUse"><rect width="1" '
            'height="1"/></pattern></defs><rect width="10" height="10" '
            'fill="url(#p)"/></svg>',
        '$_svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur '
            'stdDeviation="1"/></filter><rect width="5" height="5" '
            'filter="url(#f)"/></svg>',
        '$_svg viewBox="0 0 10 10"><rect width="5" height="5" '
            'style="filter: blur(1px)"/></svg>',
      ]) {
        final image = SvgImage.parse(source);
        expect(image, isNotNull);
        expect(image?.isRecorded, isFalse, reason: source);
      }
    });

    test('one that shows pictures is not', () {
      final image = SvgImage.parse(
        '$_svg viewBox="0 0 10 10"><image width="10" height="10" '
        'href="data:image/svg+xml,%3Csvg xmlns=%22http://www.w3.org/2000/svg'
        '%22/%3E"/></svg>',
      );
      expect(image?.isRecorded, isFalse);
    });

    test('a recording dropped is made again when next drawn', () async {
      final image = SvgImage.parse(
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
          // Its shadow's blur filter left out: filters are not recorded.
          File('test/data/badge.svg')
              .readAsStringSync()
              .replaceAll('filter="url(#blur)"', '')
              .replaceAll(
                '<filter id="blur"><feGaussianBlur stdDeviation="16"/></filter>',
                '',
              ),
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
          final recorded = SvgImage.parse(source);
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
