import 'dart:math' as math;

import 'package:fluffy_svg/engine.dart';
import 'package:flutter_test/flutter_test.dart';

final RegExp _pattern = RegExp(
  r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*([a-zA-Z%]*)\s*$',
);

void main() {
  test('a length splits into its number and unit, and a list into its '
      'parts, as the expressions do', () {
    const alphabet = [
      ' ',
      '\t',
      '\n',
      '\u000b',
      '\u000c',
      '\r',
      ' ',
      ' ',
      '+',
      '\u1680',
      '\u3000',
      '\ufeff',
      '\u0085',
      '\u180e',
      '\u200b',
      '\u2028',
      '\u205f',
      '@',
      '[',
      'Z',
      '`',
      '{',
      '-',
      '.',
      'e',
      'E',
      '0',
      '1',
      '5',
      '9',
      'p',
      'x',
      'm',
      '%',
      ',',
      '(',
    ];
    final random = math.Random(7);
    final cases = [
      '12',
      ' 12.5px ',
      '.5',
      '5.',
      '+.5e-3em',
      '1e',
      '1e5',
      '1e5x',
      '1.e5',
      '1 e5',
      '1.5.5',
      '.',
      '+',
      '',
      '50%',
      '-0',
      '3 px',
      '3px ',
      ' 3',
      '1E+2',
      '7%%',
      'px',
      '1x2',
      for (var index = 0; index < 20000; index++)
        String.fromCharCodes([
          for (var at = random.nextInt(9); at > 0; at--)
            alphabet[random.nextInt(alphabet.length)].codeUnitAt(0),
        ]),
    ];
    for (final raw in cases) {
      final match = _pattern.firstMatch(raw);
      final parts = svgLengthParts(raw);
      expect(parts?.number, match?.group(1), reason: '"$raw"');
      expect(parts?.unit, match?.group(2), reason: '"$raw"');
      expect(
        svgListParts(raw),
        raw.trim().split(RegExp(r'[\s,]+')),
        reason: '"$raw"',
      );
    }
  });
}
