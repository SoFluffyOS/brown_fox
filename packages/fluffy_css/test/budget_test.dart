import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/src/grammar/css_token.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  group('value tokens', () {
    test('a value with more component values than the limit is no value', () {
      final value = List.filled(300, 'a').join(' ');
      expect(CssTokenizer.tokenize(value, maxTokens: 400), hasLength(300));
      expect(CssTokenizer.tokenize(value, maxTokens: 100), isNull);
    });

    test('the default limit is far above a real value', () {
      final value = List.filled(5000, '1px').join(' ');
      expect(CssTokenizer.tokenize(value), hasLength(5000));
    });
  });

  group('rules of a sheet', () {
    test('rules past the limit are not read, and the sheet says so', () {
      final parser = StyleSheetParser(AtomTable())..maxRules = 50;
      final sheet = parser.parse(List.filled(1000, 'a{color:red}').join('\n'));
      expect(sheet.rules, hasLength(50));
      expect(sheet.stopped?.budget, 'CSS rules');
      expect(sheet.stopped?.limit, 50);
    });

    test('a sheet inside the limit says nothing', () {
      final parser = StyleSheetParser(AtomTable())..maxRules = 50;
      final sheet = parser.parse(List.filled(40, 'a{color:red}').join('\n'));
      expect(sheet.stopped, isNull);
    });

    test('at-rules nested far past any real sheet are dropped', () {
      final parser = StyleSheetParser(AtomTable());
      const levels = 3000;
      final css =
          '${'@media screen{' * levels}a{color:red}${'}' * levels}b{color:blue}';
      final sheet = parser.parse(css);
      expect(sheet.rules, hasLength(1));
      expect(sheet.stopped?.budget, 'CSS rule nesting');
    });

    test('rules nested in rules stop at the same depth', () {
      final parser = StyleSheetParser(AtomTable());
      const levels = 400;
      final css = '${'a{' * levels}color:red${'}' * levels}\nb{color:blue}';
      final sheet = parser.parse(css);
      expect(sheet.rules.length, lessThanOrEqualTo(PageLimits.cssNesting + 1));
      expect(sheet.stopped?.budget, 'CSS rule nesting');
    });

    test('ordinary nesting is read whole', () {
      final parser = StyleSheetParser(AtomTable());
      final sheet = parser.parse(
        '@media screen{@supports (display:grid){a{b{c{color:red}}}}}',
      );
      expect(sheet.rules, hasLength(3));
      expect(sheet.stopped, isNull);
    });
  });

  group('var() substitution', () {
    /// Each custom property repeats the one before it ten times; the last
    /// one is ten to the power of [levels] times as long as the first.
    String blowUp(int levels, {int seedLength = 100}) {
      final buffer = StringBuffer('--v0: ${'x' * seedLength};');
      for (var level = 1; level <= levels; level++) {
        buffer.write(
          '--v$level: ${List.filled(10, 'var(--v${level - 1})').join(' ')};',
        );
      }
      return buffer.toString();
    }

    test('a value that grows past the limit is invalid, and reported', () {
      final doc = StyledDocument(
        '<p id="t">x</p>',
        extraCss: 'p { ${blowUp(5)} width: 7px; width: var(--v5) }',
      );
      expect(doc.engine.budgetStops, isNotEmpty);
      expect(doc.engine.budgetStops.first.budget, 'CSS substituted value');
    });

    test('a value inside the limit is substituted', () {
      final doc = StyledDocument(
        '<p id="t">x</p>',
        extraCss:
            'p { ${blowUp(2, seedLength: 1)} --w: var(--v1); '
            'width: 7px; }',
      );
      expect(doc.engine.budgetStops, isEmpty);
    });
  });
}
