import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

/// `[name~=word]` finds the word among the value's whitespace-separated
/// words without splitting the value into a list of strings for every
/// element it is tried on, and answers as the split did.
void main() {
  final matcher = SelectorMatcher(DocumentArena(AtomTable()));

  bool includes(String value, String word) => matcher.attributeValueMatches(
    AttributeSelector(
      name: 1,
      operator: AttributeOperator.includes,
      value: word,
    ),
    value,
  );

  bool split(String value, String word) =>
      value.split(RegExp(r'\s+')).contains(word);

  test('words between spaces, tabs and other white space', () {
    expect(includes('a b c', 'b'), isTrue);
    expect(includes('ab b-c', 'b'), isFalse);
    expect(includes('b', 'b'), isTrue);
    expect(includes('x\tb\ny', 'b'), isTrue);
    expect(includes('x\u00A0b', 'b'), isTrue);
    expect(includes('xb bx', 'b'), isFalse);
    expect(includes('bb b', 'b'), isTrue);
    expect(includes('', 'b'), isFalse);
  });

  test('answers as splitting the value did, empty and spaced words too', () {
    const pieces = [
      'a',
      'b',
      'ab',
      'b-',
      ' ',
      '\t',
      '\n',
      '\u00A0',
      '\u2003',
      '\u180E',
      '\u200B',
      '\u3000',
      '\uFEFF',
      '\u2028',
      '',
    ];
    const words = ['a', 'b', 'ab', '', 'a b', 'b-', '\u180E', '\u200B'];
    final random = math.Random(7);
    for (var round = 0; round < 4000; round++) {
      final value = [
        for (var piece = random.nextInt(6); piece > 0; piece--)
          pieces[random.nextInt(pieces.length)],
      ].join();
      for (final word in words) {
        expect(
          includes(value, word),
          split(value, word),
          reason: '${value.codeUnits} ~= ${word.codeUnits}',
        );
      }
    }
  });
}
