import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// The runs Chrome's script run iterator cuts text into (checked against
/// Chrome's fallback fonts, line probe page cjkfallback).
void main() {
  List<(String, int)> runs(String text) {
    var from = 0;
    return [
      for (final (end, script) in ScriptRuns.of(text))
        (text.substring(from, from = end), script),
    ];
  }

  const latin = UnicodeScripts.latin;
  const han = UnicodeScripts.han;
  const bopomofo = UnicodeScripts.bopomofo;

  test('Common joins the run it is in', () {
    expect(runs('a, b'), [('a, b', latin)]);
    expect(runs('1 2'), [('1 2', UnicodeScripts.common)]);
  });

  test('CJK punctuation is of the scripts that write with it', () {
    expect(runs('x「'), [('x', latin), ('「', bopomofo)]);
    expect(runs('「次」'), [('「次」', han)]);
    expect(runs('x「「次'), [('x', latin), ('「「次', han)]);
    expect(runs('1「2'), [('1「2', bopomofo)]);
  });

  test('a closing bracket takes the script of its opening one', () {
    expect(runs('「次x」'), [('「次', han), ('x', latin), ('」', han)]);
    expect(runs('ab「cd」ef'), [
      ('ab', latin),
      ('「', bopomofo),
      ('cd', latin),
      ('」', bopomofo),
      ('ef', latin),
    ]);
  });

  test('a wide opening bracket of Common is of the Han scripts', () {
    expect(runs('x（次）'), [('x', latin), ('（次）', han)]);
    expect(runs('x(次)'), [('x(', latin), ('次', han), (')', latin)]);
  });

  test('kana are one script', () {
    expect(runs('かなカナ'), [('かなカナ', UnicodeScripts.hiragana)]);
  });
}
