import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A word breaks at its soft hyphens, which count in its narrowest width
/// with the hyphen drawn where a line ends at one, as Chrome has it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 10px letters, the hyphen as wide.
  FluffyDocument pageOf(String style, String text) => layoutHtml(
    '<div style="font:10px/10px x"><div id=c style="$style">$text</div></div>',
  );

  test('the narrowest width counts the hyphen after a piece', () {
    expect(
      pageOf('width:min-content', 'ab&shy;cd&shy;ef gh').boxOf('c').width,
      30,
    );
    expect(pageOf('width:min-content', 'ab&shy;cdef').boxOf('c').width, 40);
    expect(pageOf('float:left', 'ab&shy;cdef').boxOf('c').width, 60);
  });

  test('a word too wide for its line breaks at its soft hyphens', () {
    final page = pageOf('width:60px', 'anti&shy;dis&shy;estab&shy;ment');
    expect(page.boxOf('c').height, 40);
  });

  test('a line that ends at a soft hyphen draws a hyphen there', () {
    final page = pageOf('width:60px', 'anti&shy;dis&shy;estab&shy;ment');
    final runs = page.layout.store.runs[page.byId('c')] ?? const [];
    final paragraph = page.layout.inline.paragraphFor(runs.single);
    expect(paragraph, isA<LaidParagraph>());
    if (paragraph is! LaidParagraph) return;
    final script = paragraph.script;
    final shy = [
      for (var at = 0; at < script.plainText.length; at++)
        if (script.plainText.codeUnitAt(at) == 0xAD) at,
    ];
    expect(shy, hasLength(3));
    for (final at in shy) {
      expect(script.rewrites[at], 0x2D, reason: 'at $at');
    }
  });
}
