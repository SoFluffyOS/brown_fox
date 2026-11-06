import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `text-transform` writes a letter with no capital of its own as the
/// letters Unicode's SpecialCasing gives it, as Chrome does: `ß` in
/// capitals is `SS`, two Ahem em boxes wide. A capitalized word keeps a
/// letter that has no single capital as it is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Box shrunk(String text, String transform) {
    final page = layoutHtml(
      '<div id="d" style="display:inline-block;font:20px/20px Ahem;'
      'text-transform:$transform">$text</div>',
    );
    return page.boxOf('d');
  }

  test('ß in capitals is SS', () {
    expect(shrunk('aß', 'uppercase').width, 60);
  });

  test('a ligature letter in capitals is its letters', () {
    expect(shrunk('ﬃ', 'uppercase').width, 60);
  });

  test('capitalize leaves ß as it is, as Chrome does', () {
    expect(shrunk('ßa', 'capitalize').width, 40);
  });

  test('Turkish and Azerbaijani case i and I by their dots', () {
    expect(TextTransform.upper('istanbul', turkic: true), '\u0130STANBUL');
    expect(
      TextTransform.lower('I\u015EIQ \u0130L', turkic: true),
      '\u0131\u015F\u0131q il',
    );
    expect(TextTransform.upper('istanbul'), 'ISTANBUL');
    expect(TextTransform.isTurkic('az-Latn'), isTrue);
    expect(TextTransform.isTurkic('en'), isFalse);
  });
}
