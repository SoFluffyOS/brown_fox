import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpx.dart';
import 'package:flutter_test/flutter_test.dart';

const _folder = 'test/fixtures/jpx';

/// The largest difference to what OpenJPEG makes of the same file.
int _difference(JpxImage image, Uint8List expected) {
  final [width, height, channels] = expected.sublist(0, 3);
  expect((image.width, image.height), (width, height));
  var largest = 0;
  for (var i = 0; i < width * height; i++) {
    for (var n = 0; n < channels; n++) {
      final actual = switch (n < image.components) {
        true => image.bytes[i * image.components + n],
        false => image.alpha?[i] ?? 0,
      };
      final wanted = expected[3 + i * channels + n];
      largest = math.max(largest, (actual - wanted).abs());
    }
  }
  return largest;
}

void main() {
  final files = [
    for (final file in Directory(_folder).listSync())
      if (file is File && file.path.endsWith('.jp2')) file,
  ]..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final name = file.uri.pathSegments.last.split('.').first;
    for (final reduction in const [0, 1]) {
      final raw = File('$_folder/$name.$reduction.raw');
      if (!raw.existsSync()) continue;
      test('decodes $name at 1/${1 << reduction}', () {
        final image = decodeJpx(
          file.readAsBytesSync(),
          shrink: 1 << reduction,
        );
        if (image == null) return fail('Nothing was decoded.');
        expect((image.fullWidth, image.fullHeight), (61, 47));
        // The lossy transform may round differently.
        expect(_difference(image, raw.readAsBytesSync()), lessThan(3));
      });
    }
  }

  test('a grid of tiles beside the picture has nothing to draw', () {
    final bytes = File('$_folder/lrcp_tiles.jp2').readAsBytesSync();
    var size = 0;
    while (bytes[size] != 0xFF || bytes[size + 1] != 0x51) {
      size++;
    }
    // Where the tiles start, and where the picture ends.
    for (final (start, end) in const [(30, 6), (34, 10)]) {
      final damaged = Uint8List.fromList(bytes);
      final header = ByteData.sublistView(damaged, size);
      header.setUint32(start, header.getUint32(end));
      expect(decodeJpx(damaged), isNull);
    }
  });

  test('a small file that claims too much is not decoded', () {
    final bytes = File('$_folder/lrcp_tiles.jp2').readAsBytesSync();
    int find(int marker) {
      var at = 0;
      while (bytes[at] != 0xFF || bytes[at + 1] != marker) {
        at++;
      }
      return at;
    }

    final size = find(0x51);
    final coding = find(0x52);
    Uint8List claim(int side) {
      final damaged = Uint8List.fromList(bytes);
      final header = ByteData.sublistView(damaged, size);
      // The picture, and one tile that covers it.
      for (final at in const [6, 10, 22, 26]) {
        header.setUint32(at, side);
      }
      return damaged;
    }

    expect(decodeJpx(claim(5000)), isNull);
    expect(decodeJpx(claim(0xFFFFFFFF)), isNull);
    // The smallest blocks there are, so there are millions.
    final blocks = claim(3000)..fillRange(coding + 10, coding + 12, 0);
    expect(decodeJpx(blocks), isNull);
  });

  test('draws what there is of a damaged file', () {
    final random = math.Random(3);
    for (final file in files) {
      final bytes = file.readAsBytesSync();
      expect(decodeJpx(bytes.sublist(0, bytes.length * 2 ~/ 3)), isNotNull);
      for (var round = 0; round < 40; round++) {
        final damaged = Uint8List.fromList(bytes);
        for (var i = 0; i < 6; i++) {
          damaged[random.nextInt(damaged.length)] = random.nextInt(256);
        }
        // Any result will do, as long as there is one.
        decodeJpx(damaged);
      }
    }
  });
}
