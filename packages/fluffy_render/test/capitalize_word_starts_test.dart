import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// `text-transform: capitalize` capitalizes the first letter of each word as
/// Chrome finds words: a word starts after white space and after most
/// punctuation (- ( / . : and the like), while an apostrophe or a middle dot
/// between letters, an underscore and digits keep a word going. Across
/// texts only the character before counts, that of any text before, under
/// capitalize or not. Checked in Chrome (round 100, t1035 / t1036).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String capitalized(String text, {int previous = 0x20}) =>
      TextTransform.capitalize(text, previous: previous);

  test('punctuation starts a word, as Chrome breaks words', () {
    expect(
      capitalized('x-ray (paren) a/b e:f c,d a.b'),
      'X-Ray (Paren) A/B E:F C,D A.B',
    );
    expect(
      capitalized('«quote» ¿qué? hello—world'),
      '«Quote» ¿Qué? Hello—World',
    );
  });

  test('an apostrophe, a middle dot, an underscore or a digit keeps it', () {
    expect(
      capitalized("o'neil rock’n’roll a·b foo_bar"),
      "O'neil Rock’n’roll A·b Foo_bar",
    );
    expect(capitalized('3d 2nd a1b c2-d'), '3d 2nd A1b C2-D');
    expect(capitalized("'quoted' 1'bb 1_bb"), "'Quoted' 1'Bb 1_bb");
  });

  test('a soft hyphen or a combining mark stays inside the word', () {
    expect(capitalized('ab\u00ADbb ab\u0301bb'), 'Ab\u00ADbb Ab\u0301bb');
  });

  test('only the character before the text counts', () {
    expect(capitalized('bb', previous: 0x61), 'bb');
    expect(capitalized('bb', previous: 0x27), 'Bb');
    expect(capitalized('bb', previous: 0x5F), 'bb');
    expect(capitalized('bb', previous: 0x2D), 'Bb');
  });

  test(
    'a letter takes its title case, or stays with no capital of its own',
    () {
      expect(capitalized('ǆemal ǉubav ß ﬁne'), 'ǅemal ǈubav ß ﬁne');
      expect(
        TextTransform.capitalize('istanbul', turkic: true),
        '\u0130stanbul',
      );
    },
  );

  // Ahem 10px: each letter 10px wide, a capital as wide, so the widths of
  // the words tell nothing; the shown text does.
  String shown(String html) {
    final doc = layoutHtml(
      '<div id="d" style="font:10px/10px Ahem">$html</div>',
      css: '.c { text-transform: capitalize }',
    );
    final runs = doc.layout.store.runs[doc.byId('d')] ?? const [];
    final paragraph = doc.layout.inline.paragraphFor(runs.single);
    if (paragraph is! LaidParagraph) return '';
    return paragraph.script.plainText;
  }

  test('a space between two capitalized spans starts the second word', () {
    expect(
      shown(
        '<span class="c">hel</span><span class="c">lo</span> '
        '<span class="c">wor</span><b class="c">ld</b>',
      ),
      'Hello World',
    );
  });

  test('so does an image, while a letter before joins', () {
    expect(
      shown(
        '<span class="c">bb</span><img style="width:5px;height:5px">'
        '<span class="c">bb</span>x<span class="c">bb</span>',
      ),
      'Bb\uFFFCBbxbb',
    );
  });
}
