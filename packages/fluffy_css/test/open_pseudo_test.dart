import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// Every expectation here was recorded from Chrome 155.
const _page = '''
<details id=d1><summary>s</summary>x</details>
<details id=d2 open><summary>s</summary>y</details>
<details id=d3 open="false"><summary>s</summary></details>
<dialog id=g1></dialog>
<dialog id=g2 open></dialog>
<select id=s1><option>a</option></select>
<div id=x1 open></div>
<input id=i1 type=date>
<div id=p1 popover>x</div>
''';

void main() {
  late StyledDocument doc;
  late SelectorParser parser;
  late SelectorMatcher matcher;

  setUp(() {
    doc = StyledDocument(_page);
    parser = SelectorParser(doc.arena.atoms);
    matcher = SelectorMatcher(doc.arena);
  });

  bool open(String id) {
    final parsed = parser.parseList(':open');
    expect(parsed, isNotEmpty);
    return matcher.matches(parsed.first, doc.byId(id));
  }

  test('a details or dialog matches :open while it has the open attribute', () {
    expect(
      [
        for (final id in ['d1', 'd2', 'd3', 'g1', 'g2']) open(id),
      ],
      [false, true, true, false, true],
    );
  });

  test('other elements never match :open, whatever attributes they have', () {
    expect(
      [
        for (final id in ['x1', 'i1', 'p1']) open(id),
      ],
      [false, false, false],
    );
  });

  test('a select matches :open only while its choices are showing', () {
    expect(open('s1'), isFalse);
    doc.arena.controls.openPicker = doc.byId('s1');
    expect(open('s1'), isTrue);
    doc.arena.controls.openPicker = DocumentArena.noNode;
    expect(open('s1'), isFalse);
  });

  test('the pseudo-class takes no arguments and has one spelling', () {
    expect(parser.parseList(':open()'), isEmpty);
    expect(parser.parseList('details:open'), isNotEmpty);
    expect(parser.parseList('details:OPEN'), isNotEmpty);
    expect(parser.parseList(':open::before'), isNotEmpty);
  });
}
