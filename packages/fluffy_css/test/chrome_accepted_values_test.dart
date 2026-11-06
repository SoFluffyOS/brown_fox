import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// Every pair below was accepted by `CSS.supports(property, value)` in
// Chrome 155 and used to be refused by the engine, which ignored the
// declaration and kept an earlier value in its place.
void main() {
  final parser = DeclarationParser(AtomTable());

  const accepted = <(String, String)>[
    ('min-width', 'min-content'),
    ('min-width', 'max-content'),
    ('min-width', 'fit-content'),
    ('max-width', 'min-content'),
    ('max-width', 'max-content'),
    ('max-width', 'fit-content'),
    ('max-width', 'stretch'),
    ('max-width', '-webkit-fill-available'),
    ('min-height', 'min-content'),
    ('max-height', 'fit-content'),
    ('min-block-size', 'max-content'),
    ('max-inline-size', 'min-content'),
    ('gap', 'normal'),
    ('gap', 'normal 10px'),
    ('gap', '10px normal'),
    ('grid-gap', 'normal'),
    ('flex-basis', 'min-content'),
    ('flex-basis', 'max-content'),
    ('flex-basis', 'fit-content'),
    ('flex-basis', 'stretch'),
    ('flex', 'min-content'),
    ('flex', 'fit-content'),
    ('align-items', 'normal'),
    ('align-self', 'normal'),
    ('align-content', 'normal'),
    ('align-content', 'baseline'),
    ('align-content', 'first baseline'),
    ('justify-content', 'normal'),
    ('justify-content', 'stretch'),
    ('justify-items', 'legacy'),
    ('place-content', 'stretch'),
    ('place-content', 'normal normal'),
    ('place-content', 'baseline'),
    ('place-content', 'safe center'),
    ('place-content', 'normal stretch'),
    ('place-items', 'normal'),
    ('place-items', 'first baseline'),
    ('place-items', 'last baseline'),
    ('place-items', 'unsafe center'),
    ('place-self', 'normal'),
    ('place-self', 'safe center'),
    ('white-space', 'wrap'),
    ('white-space', 'collapse'),
    ('white-space', 'preserve'),
    ('white-space', 'collapse wrap'),
    ('white-space', 'collapse nowrap'),
    ('white-space', 'preserve nowrap'),
    ('display', '-webkit-box'),
    ('display', '-webkit-flex'),
    ('display', '-webkit-inline-box'),
    ('display', 'flow'),
    ('pointer-events', 'visible'),
    ('pointer-events', 'all'),
    ('pointer-events', 'fill'),
    ('pointer-events', 'stroke'),
    ('border-top-left-radius', '10px 20px'),
    ('border-bottom-right-radius', '50% 50%'),
    ('border-top-right-radius', '0 0'),
    ('font-size', 'calc(100% - 10px)'),
    ('flex-wrap', 'balance'),
    ('flex-flow', 'balance'),
    ('list-style-type', 'foo'),
    ('list-style-type', 'min-content'),
    ('list-style-type', 'lower-greek'),
    ('color', 'menu'),
    ('background-color', 'background'),
    ('border-color', 'InfoText'),
    ('outline-color', 'ThreeDFace'),
  ];

  test('values Chrome supports are read', () {
    final refused = [
      for (final (property, value) in accepted)
        if (parser.expand(property, value) == null) '$property: $value',
    ];
    expect(refused, isEmpty);
  });

  test('a limit of min-content or max-content is kept across, and along as '
      'a minimum only', () {
    final width = parser.expand('max-width', 'max-content');
    expect(width?.single.value.kind, ValueKind.keyword);
    expect(
      parser.expand('max-height', 'max-content')?.single.value.kind,
      ValueKind.none,
    );
    expect(
      parser.expand('min-height', 'min-content')?.single.value.kind,
      ValueKind.keyword,
    );
    expect(
      parser.expand('max-width', 'stretch')?.single.value.kind,
      ValueKind.none,
    );
  });

  test('flex takes 1 1 for what it leaves out', () {
    List<double> numbers(String value) => [
      for (final longhand in parser.expand('flex', value) ?? const [])
        longhand.value.number,
    ];
    expect(numbers('10px').take(2), [1, 1]);
    expect(numbers('2').take(2), [2, 1]);
    expect(numbers('10px 3').take(2), [3, 1]);
    expect(numbers('none').take(2), [0, 0]);
  });

  test('white-space written as its parts is the keyword they make', () {
    int? keyword(String value) =>
        parser.expand('white-space', value)?.first.value.number.toInt();
    expect(keyword('preserve nowrap'), Kw.pre);
    expect(keyword('preserve'), Kw.preWrap);
    expect(keyword('collapse nowrap'), Kw.nowrap);
    expect(keyword('collapse wrap'), Kw.normal);
    expect(keyword('wrap'), Kw.normal);
  });

  test('values Chrome refuses stay refused', () {
    expect(parser.expand('gap', '-1px'), isNull);
    expect(parser.expand('min-width', 'normal'), isNull);
    expect(parser.expand('place-items', 'safe'), isNull);
    expect(parser.expand('white-space', 'collapse collapse'), isNull);
    expect(parser.expand('flex', '1 2 3 4'), isNull);
  });
}
