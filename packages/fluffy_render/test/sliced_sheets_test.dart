import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// A `<style>` of [rules] rules, each for a class of its own.
String _sheet(String prefix, int rules) => [
  '<style>',
  for (var index = 0; index < rules; index++)
    '.$prefix$index { margin-left: ${index % 9}px }',
  '</style>',
].join();

String _page() =>
    '<!doctype html><html><head>${_sheet('a', 2000)}${_sheet('b', 2000)}'
    '<style>@font-face { font-family: Late; src: url(late.woff2) } '
    '#box { width: 40px; font-family: Late }</style></head>'
    '<body><div id="box" class="a7 b8">x</div><p class="b1999">y</p>'
    '</body></html>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a sliced cascade reads one sheet a slice when slices are short, '
      'and files the rules of the sheets over slices too', () {
    final document = FluffyDocument()..parse(StringSourceText(_page()));
    final before = document.styles.sheetsVersion;
    expect(document.applyStylesSlice(Duration.zero), isFalse);
    expect(document.styles.sheetsVersion - before, 1);
    var slices = 1;
    while (!document.applyStylesSlice(Duration.zero)) {
      slices++;
      expect(slices, lessThan(500));
    }
    expect(document.styles.sheetsVersion - before, 3);
    // Three sheets, then 4,000 rules filed 256 at a time.
    expect(slices, greaterThan(10));

    final whole = FluffyDocument()
      ..parse(StringSourceText(_page()))
      ..applyStyles();
    for (var node = 0; node < whole.arena.length; node++) {
      if (!whole.arena.isElement(node)) continue;
      expect(document.styles.styleOf(node), whole.styles.styleOf(node));
    }
    expect(
      document.styles.styleOf(document.byId('box')).pxOf(Prop.width),
      40,
    );
    expect(
      [for (final face in document.fontFaces) face.family],
      [for (final face in whole.fontFaces) face.family],
    );
  });

  test('a sliced cascade with time to spare reads every sheet in its first '
      'slice', () {
    final document = FluffyDocument()..parse(StringSourceText(_page()));
    final before = document.styles.sheetsVersion;
    expect(document.applyStylesSlice(const Duration(seconds: 10)), isTrue);
    expect(document.styles.sheetsVersion - before, 3);
    expect(
      document.styles.styleOf(document.byId('box')).pxOf(Prop.width),
      40,
    );
  });
}
