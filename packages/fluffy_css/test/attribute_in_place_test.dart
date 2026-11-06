import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

/// Attribute selectors read the value where the parser left it instead of
/// copying it out for every element tried, and answer as the copied value
/// did: values with character references, set by script, empty or spaced.
void main() {
  test('every operator answers as on the copied value', () {
    const values = [
      'a',
      'ab',
      'a-b',
      'b a',
      ' a ',
      '',
      'x.pdf',
      'X.PDF',
      'a&amp;b',
      'a&b',
      'tab\there',
      'a  b',
      'en-US',
      'en',
      'é-a',
      '-',
      'ba',
    ];
    final html = [
      for (final (index, value) in values.indexed)
        '<p id="p$index" data-v="$value"></p>',
      '<p id="none"></p>',
    ].join();
    final arena = DocumentArena(AtomTable());
    HtmlParser(arena).parse(StringSourceText(html));
    final name = arena.atoms.intern('data-v');
    final script = arena.elementById(arena.atoms.intern('p1'));
    arena.setAttribute(script, name, 'set by script');
    final matcher = SelectorMatcher(arena);
    const expected = [
      'a',
      'b',
      'ab',
      '',
      'a-b',
      '.pdf',
      '.PDF',
      'en',
      'a&b',
      'a b',
      'x',
      '-',
      'é',
      'here',
      'script',
    ];
    var checked = 0;
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node) || arena.tagAtom[node] != Atoms.p) continue;
      for (final operator in AttributeOperator.values) {
        for (final value in expected) {
          for (final ignoreCase in [false, true]) {
            final selector = AttributeSelector(
              name: name,
              operator: operator,
              value: value,
              ignoreCase: ignoreCase,
            );
            final raw = arena.attribute(node, name);
            final copied = switch (raw) {
              null => false,
              final text => matcher.attributeValueMatches(selector, text),
            };
            final inPlace = matcher.compoundMatches(
              CompoundSelector(attributes: [selector]),
              node,
            );
            expect(inPlace, copied, reason: '[$operator "$value"] on "$raw"');
            checked++;
          }
        }
      }
    }
    expect(checked, greaterThan(3000));
  });
}
