import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/inflate.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sample(int seed, int length, int symbols) {
  final random = Random(seed);
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    final copies = i > 300 && random.nextInt(4) == 0;
    bytes[i] = switch (copies) {
      true => bytes[i - 1 - random.nextInt(299)],
      false => random.nextInt(symbols),
    };
  }
  return bytes;
}

void main() {
  test('matches zlib at every level, size and alphabet', () {
    for (final level in [0, 1, 6, 9]) {
      for (final length in [0, 1, 7, 259, 5000, 200000]) {
        for (final symbols in [1, 3, 40, 256]) {
          final data = _sample(length + symbols, length, symbols);
          final packed = Uint8List.fromList(
            ZLibEncoder(level: level).convert(data),
          );
          expect(inflate(packed), data, reason: '$level $length $symbols');
          final raw = Uint8List.fromList(
            ZLibEncoder(level: level, raw: true).convert(data),
          );
          expect(inflate(raw), data, reason: 'raw $level $length $symbols');
        }
      }
    }
  });

  test('keeps what was decoded before the input ends or breaks', () {
    final data = _sample(5, 60000, 60);
    final packed = Uint8List.fromList(ZLibEncoder().convert(data));
    final cut = inflate(Uint8List.sublistView(packed, 0, packed.length ~/ 2));
    expect(cut.length, greaterThan(20000));
    expect(cut, data.sublist(0, cut.length));
    final random = Random(3);
    for (var i = 0; i < 300; i++) {
      final broken = Uint8List.fromList(packed);
      broken[random.nextInt(broken.length)] ^= 1 << random.nextInt(8);
      inflate(broken);
    }
  });
}
