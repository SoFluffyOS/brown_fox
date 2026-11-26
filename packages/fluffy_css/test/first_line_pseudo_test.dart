import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('::first-line and :first-line rules give an element the style of its '
      'first line, inherited from it', () {
    final doc = StyledDocument(
      '<style>#a::first-line{color:#f00;font-size:20px}'
      'div:first-line{color:#00f}</style>'
      '<p id="a" style="font-weight:700">text</p><div id="b">x</div>'
      '<p id="c">none</p>',
    );
    final a = doc.engine.firstLineOf(doc.byId('a'));
    expect(a?.color, 0xFFFF0000);
    expect(a?.fontSize, 20);
    expect(a?.fontWeight, 700);
    expect(doc.engine.firstLineOf(doc.byId('b'))?.color, 0xFF0000FF);
    expect(doc.engine.firstLineOf(doc.byId('c')), isNull);
  });

  test('a style on the first line takes the line\'s values where it holds '
      'the block\'s, and keeps its own', () {
    final doc = StyledDocument(
      '<style>#a::first-line{color:#f00;font-size:20px}</style>'
      '<p id="a">a <b id="b" style="color:#0f0">b</b></p>',
    );
    final engine = doc.engine;
    final block = engine.styleOf(doc.byId('a'));
    final line = engine.firstLineOf(doc.byId('a'));
    expect(line, isNotNull);
    if (line == null) return;
    final bold = engine.onFirstLine(
      engine.styleOf(doc.byId('b')),
      block,
      line,
    );
    expect(bold.color, 0xFF00FF00);
    expect(bold.fontSize, 20);
    expect(engine.onFirstLine(block, block, line).color, 0xFFFF0000);
  });

  test('::first-line and :first-line name the first line', () {
    final parser = SelectorParser(AtomTable());
    for (final text in ['p::first-line', 'p:first-line']) {
      final selector = parser.parseList(text).single;
      expect(selector.pseudoElement, PseudoElement.firstLine);
    }
  });
}
