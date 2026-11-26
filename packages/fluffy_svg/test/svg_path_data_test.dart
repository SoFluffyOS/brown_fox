import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SvgPathData', () {
    const drawn = [
      'M10 10 L20 20',
      'M0 0 C10 50 20 -50 30 0',
      'm1.5 2.25 h10 v-3 q4 8 -2 6 t3 3 z m20 20 l1 1',
      'M10 80 A 45 45 0 0 0 125 125 L 125 80 Z',
      'M1.123456789 2.98765432 L3.3333333333 4.1',
      'M0 0 L10 0 Z L5 5',
      'M2 2 S8 -4 12 2 T20 2',
      'M0,0l.5.5.5-.5',
      '',
    ];

    for (final data in drawn) {
      test('gives the box and the path the engine gives for "$data"', () {
        final read = SvgPathData.parse(data);
        final parsed = SvgPathParser.parse(data);
        expect(read.bounds, parsed.getBounds());
        expect(read.toPath().getBounds(), parsed.getBounds());
      });
    }

    const looseMoves = ['M7 7', 'M0 0 M5 5 L6 6', 'M1 1 L2 2 M50 50', 'M1 1 Z'];
    for (final data in looseMoves) {
      test('leaves the box of "$data", with a move nothing is drawn from, '
          'to the engine', () {
        final read = SvgPathData.parse(data);
        expect(read.bounds, isNull);
        expect(
          read.toPath().getBounds(),
          SvgPathParser.parse(data).getBounds(),
        );
      });
    }

    test('stops where the parser stops at an ampersand', () {
      const text = 'M0 0 L10 10 &amp;';
      expect(SvgPathData.parseSpan(text, 0, text.length), isNull);
    });
  });
}
