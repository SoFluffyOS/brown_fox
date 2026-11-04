import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Chrome picks the face of what a text's fonts lack by a hint character of
/// each script run (checked against Chrome, line probe page cjkfallback).
void main() {
  // M draws CJK punctuation only, C ideographs and punctuation, as Noto
  // Sans Mongolian and Noto Sans CJK do; the language puts M first.
  const punctuation = {0x3001, 0x3002, 0x300C, 0x300D};
  bool covers(String face, int codePoint) => switch (face) {
    'M' => punctuation.contains(codePoint),
    _ => codePoint >= 0x3000 && codePoint < 0xA000,
  };
  String? faceFor(int codePoint) => switch (punctuation.contains(codePoint)) {
    true => 'M',
    false when codePoint >= 0x3000 => 'C',
    false => null,
  };

  String facesOf(String text) {
    final faces = HintedFallback.facesOf<String>(
      text,
      owned: (codePoint) => codePoint < 0x80,
      faceFor: faceFor,
      covers: covers,
    );
    return [
      for (var index = 0; index < text.length; index++) faces[index] ?? '.',
    ].join();
  }

  test('a lone mark takes its own face', () {
    expect(facesOf('x「'), '.M');
    expect(facesOf('「」'), 'MM');
    expect(facesOf('1「2'), '.M.');
  });

  test('a mark with an ideograph in its run takes the ideograph\'s', () {
    expect(facesOf('「次」'), 'CCC');
    expect(facesOf('x「次」y'), '.CCC.');
    expect(facesOf('次「'), 'CC');
  });

  test('the hint is the first character after the first that has a script', () {
    expect(facesOf('x「「次'), '.MMC');
    expect(facesOf('x「、次'), '.MMC');
  });

  test('characters its fonts draw are no part of the text left', () {
    expect(facesOf('x「 次'), '.C.C');
  });
}
