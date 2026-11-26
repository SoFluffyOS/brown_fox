import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// `::first-letter` takes the first letter of a block's text, with the
/// punctuation around it, into a box of its own style.
void main() {
  test('the letter takes the punctuation before and after it', () {
    expect(FirstLetter.of('Hello')?.letters, 'H');
    expect(FirstLetter.of('  \n "Quoted"')?.letters, '"Q');
    expect(FirstLetter.of('  \n "Quoted"')?.end, 6);
    expect(FirstLetter.of('A. B')?.letters, 'A.');
    expect(FirstLetter.of('été')?.letters, 'é');
    expect(FirstLetter.of('   '), isNull);
    expect(FirstLetter.of('...'), isNull);
  });

  (DocumentArena, StyleEngine, int) styled(String html) {
    final document = StyledDocument(html);
    return (document.arena, document.engine, document.byTag('p'));
  }

  test("a block's first letter is a box of the rule's style that its text "
      'no longer shows', () {
    final (arena, engine, p) = styled(
      '<style>p::first-letter { color: rgb(255, 0, 0); float: left }</style>'
      '<p> Hello</p>',
    );
    final box = arena.pseudoOf(p, before: true);
    expect(box, isNot(DocumentArena.noNode));
    expect(engine.isFirstLetterBox(box), isTrue);
    expect(arena.textOf(arena.firstChildIdx[box]), 'H');
    expect(engine.styleOf(box).color, 0xFFFF0000);
    expect(engine.styleOf(box).isFloat, isTrue);
    expect(arena.textCuts[arena.firstChildIdx[p]], 2);
  });

  test('the one-colon form matches too', () {
    final (arena, _, p) = styled(
      '<style>p:first-letter { color: red }</style><p>Hi</p>',
    );
    expect(arena.pseudoOf(p, before: true), isNot(DocumentArena.noNode));
  });

  test('an inline block, a ::before or no rule leaves the text whole', () {
    for (final html in [
      '<style>p::first-letter { color: red }</style>'
          '<p><b style="display:inline-block">Hi</b></p>',
      '<style>p::first-letter { color: red } p::before { content: "x" }'
          '</style><p>Hi</p>',
      '<style>span::first-letter { color: red }</style><p>Hi</p>',
      '<style>p::first-letter { color: red }</style>'
          '<p style="display:inline">Hi</p>',
    ]) {
      final (arena, engine, p) = styled(html);
      final box = arena.pseudoOf(p, before: true);
      expect(engine.isFirstLetterBox(box), isFalse, reason: html);
      expect(arena.textCuts, isEmpty, reason: html);
    }
  });
}
