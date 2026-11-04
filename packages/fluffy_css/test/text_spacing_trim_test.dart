import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// text-spacing-trim takes the values Chrome takes, and is inherited.
void main() {
  final parser = DeclarationParser(AtomTable());

  int? keyword(String value) => switch (parser.expand(
    'text-spacing-trim',
    value,
  )) {
    [(prop: _, :final value)] when value.kind == ValueKind.keyword =>
      value.number.toInt(),
    _ => null,
  };

  test('the values Chrome takes are read', () {
    expect(parser.expand('text-spacing-trim', 'normal'), isNotNull);
    expect(keyword('space-all'), Kw.spaceAll);
    expect(keyword('space-first'), Kw.spaceFirst);
    expect(keyword('trim-start'), Kw.trimStart);
    expect(Kw.nameOf(Kw.spaceAll), 'space-all');
  });

  test('values Chrome does not take are dropped', () {
    expect(parser.expand('text-spacing-trim', 'trim-both'), isNull);
    expect(parser.expand('text-spacing-trim', 'auto'), isNull);
  });

  test('it is inherited and normal at first', () {
    final info = PropertyTable.infos[Prop.textSpacingTrim];
    expect(info.name, 'text-spacing-trim');
    expect(info.inherited, isTrue);
    expect(info.initial.number.toInt(), Kw.normal);
  });
}
