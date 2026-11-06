import 'package:fluffy_render/src/document/sheet_texts.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether a sheet imports others is asked of every sheet a page reads,
/// megabytes of CSS on large sites; the scan stops only at `@` signs and
/// answers as a search for `@import` anywhere in the text does.
void main() {
  test('finds @import wherever it stands, as a substring search does', () {
    const texts = [
      '',
      '@',
      '@impor',
      '@import',
      'a{}@import "x.css";',
      '@media print{}@@import url(y)',
      '@IMPORT "case.css";',
      'p::before{content:"@import"}',
      '@importx',
      'x@impor',
      'été { } @import "b";',
    ];
    for (final text in texts) {
      expect(
        SheetTexts.hasImport(text),
        text.contains('@import'),
        reason: text,
      );
    }
  });

  test('a two-byte sheet of megabytes with one @import at its end', () {
    final body = List.filled(40000, '.cé { color: red } @media x {}').join();
    expect(SheetTexts.hasImport(body), isFalse);
    expect(SheetTexts.hasImport('$body@import "z";'), isTrue);
  });
}
