import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// The `hanging` and `each-line` keywords of text-indent, which Chrome lays
// out, are kept beside its length in a longhand pages cannot write.
void main() {
  final parser = DeclarationParser(AtomTable());

  Map<int, CssValue>? expand(String value) => switch (parser.expand(
    'text-indent',
    value,
  )) {
    null => null,
    final longhands => {for (final (:prop, :value) in longhands) prop: value},
  };

  test('the keywords are kept as bits beside the length', () {
    final both = expand('2em each-line hanging');
    expect(both?[Prop.textIndent]?.em, 2);
    expect(
      both?[Prop.textIndentMode]?.number,
      TextIndentMode.hanging | TextIndentMode.eachLine,
    );
    expect(expand('-10px')?[Prop.textIndentMode]?.number, 0);
    expect(
      expand('hanging calc(10% - 4px)')?[Prop.textIndentMode]?.number,
      TextIndentMode.hanging,
    );
  });

  test('a value that is not one length and each keyword once is dropped', () {
    expect(expand('hanging'), isNull);
    expect(expand('1px hanging hanging'), isNull);
    expect(expand('1px 2px'), isNull);
  });

  test('a keyword for every property resets the keywords too', () {
    final inherited = expand('inherit');
    expect(inherited?[Prop.textIndent]?.kind, ValueKind.inherit);
    expect(inherited?[Prop.textIndentMode]?.kind, ValueKind.inherit);
  });

  test('pages cannot write the longhand of the keywords', () {
    expect(parser.knows(TextIndentMode.property), isFalse);
    expect(parser.expand(TextIndentMode.property, '1'), isNull);
  });

  test('the keywords are written back after the length', () {
    expect(
      TextIndentMode.write('40px', TextIndentMode.hanging),
      '40px hanging',
    );
    expect(TextIndentMode.write('0px', 3), '0px hanging each-line');
  });
}
