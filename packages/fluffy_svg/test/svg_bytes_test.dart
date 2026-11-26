import 'dart:typed_data';

import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bytes that start with a UTF-16 byte order mark are read as UTF-16', () {
    final units = '<svg><text>é</text></svg>'.codeUnits;
    final little = [
      0xFF,
      0xFE,
      for (final unit in units) ...[unit & 0xFF, unit >> 8],
    ];
    final big = [
      0xFE,
      0xFF,
      for (final unit in units) ...[unit >> 8, unit & 0xFF],
    ];
    expect(
      decodeSvgBytes(Uint8List.fromList(little)),
      '<svg><text>é</text></svg>',
    );
    expect(
      decodeSvgBytes(Uint8List.fromList(big)),
      '<svg><text>é</text></svg>',
    );
  });
}
