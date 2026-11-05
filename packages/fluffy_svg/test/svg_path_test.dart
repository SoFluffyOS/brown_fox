import 'dart:math' as math;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keeps the points path data moves and draws lines to.
final class _Points implements SvgPathSink {
  final List<double> values = [];

  @override
  void command() {}

  @override
  void moveTo(double x, double y) => values.addAll([x, y]);

  @override
  void lineTo(double x, double y) => values.addAll([x, y]);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => values.addAll([x1, y1, x2, y2, x3, y3]);

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) =>
      values.addAll([x1, y1, x2, y2]);

  @override
  void close() {}
}

List<double> points(String data) {
  final sink = _Points();
  SvgPathParser.parseInto(data, sink);
  return sink.values;
}

void main() {
  test('numbers read as the text says, to the last bit', () {
    final random = math.Random(7);
    final texts = <String>[
      '0',
      '-0',
      '+5',
      '.5',
      '-.25',
      '5.',
      '1e3',
      '1E-3',
      '2.5e+2',
      '123456789012345678901234',
      '0.000000000000000000000001',
      '3.14159265358979323846',
      '0.1',
      '0.3',
      '1.0000000000000002',
      for (var index = 0; index < 2000; index++)
        switch (index % 4) {
          0 => (random.nextDouble() * 1000 - 500).toStringAsFixed(
            random.nextInt(7),
          ),
          1 => (random.nextDouble() * 10).toString(),
          2 => '${random.nextInt(100000)}.${random.nextInt(100000)}',
          _ => (random.nextDouble() * 1e-3).toStringAsPrecision(
            1 + random.nextInt(16),
          ),
        },
    ];
    for (final text in texts) {
      final read = points('M$text 0');
      expect(read.first, double.parse(text), reason: text);
    }
  });

  test('numbers run together as path data allows', () {
    expect(points('M1-2.5.5-1L-.5-1e1'), [1, -2.5, 0.5, -1, -0.5, -10]);
    expect(points('m10 10 5 5h2v-3z'), [10, 10, 15, 15, 17, 15, 17, 12]);
    expect(points('M1 2a1 1 0 00.5.5').first, 1);
  });

  test('data stops at the first error and keeps what came before', () {
    expect(points('M1 2 L3 4 L5'), [1, 2, 3, 4]);
    expect(points('M1 2 X 3 4'), [1, 2]);
    expect(points('1 2'), isEmpty);
  });
}
