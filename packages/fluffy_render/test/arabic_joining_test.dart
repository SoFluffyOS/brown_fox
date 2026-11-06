import 'package:fluffy_render/src/layout/arabic_joining.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which letters at the edge between two texts join across it, for the
/// joiners written there (the shaped widths are checked with
/// tool/line_probe.sh, page arabic, cases a15 to a20).
void main() {
  test('a dual joining letter joins the letter after it', () {
    expect(ArabicJoining.joinsNext('ال'), isTrue);
    expect(ArabicJoining.joinsNext('بِ'), isTrue);
    expect(ArabicJoining.joinsNext('ـ'), isTrue);
  });

  test('a right joining letter, a space or a Latin letter does not', () {
    expect(ArabicJoining.joinsNext('دار'), isFalse);
    expect(ArabicJoining.joinsNext('بب '), isFalse);
    expect(ArabicJoining.joinsNext('abc'), isFalse);
  });

  test('a dual or right joining letter joins the letter before it', () {
    expect(ArabicJoining.joinsPrevious('عربية'), isTrue);
    expect(ArabicJoining.joinsPrevious('ا'), isTrue);
    expect(ArabicJoining.joinsPrevious(' ب'), isFalse);
    expect(ArabicJoining.joinsPrevious(''), isFalse);
  });
}
