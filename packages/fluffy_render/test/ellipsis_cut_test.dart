import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/src/layout/ellipsis_cut.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The last line a line clamp keeps is cut, as Chrome truncates it, where
/// its ellipsis fits after it: a word longer than the line too, and an
/// aligned line keeps the offset its whole text gave it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double? cutOf(String style, String text) {
    final page = layoutHtml(
      '<div id=c style="font:10px/10px x;display:-webkit-box;'
      '-webkit-box-orient:vertical;-webkit-line-clamp:1;overflow:hidden;'
      '$style">$text</div>',
    );
    final runs = page.layout.store.runs[page.byId('c')] ?? const [];
    final paragraph = page.layout.inline.paragraphFor(runs.single);
    expect(paragraph, isA<LaidParagraph>());
    if (paragraph is! LaidParagraph) return null;
    expect(paragraph.script.endsClamped, isTrue);
    return EllipsisCut.of(paragraph.native, 0, paragraph.script.lineWidth, 10);
  }

  test('a word longer than the line is cut where the ellipsis fits', () {
    expect(cutOf('width:100px', 'abcdefghijklmno pq'), 90);
  });

  test('a line with room for its ellipsis is not cut', () {
    expect(cutOf('width:100px', 'abcdefgh ijk'), isNull);
  });

  test('a right-aligned line is cut counting from where it starts', () {
    expect(cutOf('width:105px;text-align:right', 'abcdefghij kl'), 95);
  });
}
