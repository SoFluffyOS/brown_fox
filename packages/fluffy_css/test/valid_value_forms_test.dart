import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// Value forms Chrome accepts on these properties, which the parser used to
// drop.
void main() {
  final parser = DeclarationParser(AtomTable());

  CssValue value(String name, String text, int prop) {
    final result = parser.expand(name, text);
    expect(result, isNotNull, reason: '$name: $text');
    final found = [
      for (final item in result ?? <LonghandValue>[])
        if (item.prop == prop) item.value,
    ];
    expect(found, isNotEmpty, reason: '$name: $text');
    return found.first;
  }

  test('newer length units', () {
    expect(value('width', '10Q', Prop.width).px, closeTo(9.449, 0.001));
    // Line heights are resolved by the cascade, 1.2em and 1.2rem without
    // one.
    final lines = value('width', '10lh', Prop.width);
    expect(lines.usesLh, isTrue);
    expect(lines.math?.resolved(10, 20, 0, 0).evaluate(0), closeTo(120, 1e-9));
    final rootLines = value('width', '2rlh', Prop.width);
    expect(
      rootLines.math?.resolved(10, 20, 0, 0).evaluate(0),
      closeTo(48, 1e-9),
    );
    expect(value('width', '3cap', Prop.width).em, closeTo(2.1, 0.001));
    expect(value('width', '4ic', Prop.width).em, 4);
  });

  test('abs, sign, round, mod, rem and calc constants', () {
    expect(value('width', 'abs(-10px)', Prop.width).px, 10);
    expect(value('width', 'round(10.5px, 1px)', Prop.width).px, 11);
    expect(value('width', 'round(down, 10.5px, 1px)', Prop.width).px, 10);
    expect(value('width', 'calc(1px + sign(-1) * 2px)', Prop.width).px, -1);
    expect(value('width', 'mod(-7px, 3px)', Prop.width).px, 2);
    expect(value('width', 'rem(-7px, 3px)', Prop.width).px, -1);
    expect(value('width', 'calc(infinity * 1px)', Prop.width).px, 33554400);
    expect(value('width', 'calc(1px / 0)', Prop.width).px, 33554400);
    expect(
      value('width', 'calc(pi * 1px)', Prop.width).px,
      closeTo(3.1416, 1e-4),
    );
    final relative = value('width', 'abs(10% - 50px)', Prop.width);
    expect(relative.math, isNotNull);
    expect(relative.math?.evaluate(200), 30);
  });

  test('sizing keywords stand for auto', () {
    for (final keyword in ['stretch', '-webkit-fill-available']) {
      expect(value('width', keyword, Prop.width).kind, ValueKind.auto);
    }
  });

  test('display, float and overflow aliases', () {
    int keyword(String name, String text, int prop) =>
        value(name, text, prop).number.toInt();
    expect(keyword('display', 'inline flex', Prop.display), Kw.inlineFlex);
    expect(keyword('display', 'block flow-root', Prop.display), Kw.flowRoot);
    expect(keyword('display', 'flow-root', Prop.display), Kw.flowRoot);
    expect(keyword('display', 'block list-item', Prop.display), Kw.listItem);
    expect(
      keyword('display', 'inline flow-root', Prop.display),
      Kw.inlineBlock,
    );
    expect(keyword('display', 'ruby', Prop.display), Kw.inline);
    expect(keyword('display', 'math', Prop.display), Kw.inline);
    // The cascade gives the logical sides the parent's direction.
    expect(keyword('float', 'inline-start', Prop.float), Kw.inlineStart);
    expect(keyword('clear', 'inline-end', Prop.clear), Kw.inlineEnd);
    expect(keyword('overflow-x', 'overlay', Prop.overflowX), Kw.auto);
    expect(keyword('font-style', 'oblique 10deg', Prop.fontStyle), Kw.oblique);
  });

  test('alignment prefixes and gap normal', () {
    int keyword(String name, String text, int prop) =>
        value(name, text, prop).number.toInt();
    expect(
      keyword('justify-content', 'safe center', Prop.justifyContent),
      Kw.center,
    );
    expect(
      keyword('align-items', 'first baseline', Prop.alignItems),
      Kw.baseline,
    );
    expect(
      keyword('justify-items', 'legacy center', Prop.justifyItems),
      Kw.center,
    );
    expect(
      value('column-gap', 'normal', Prop.columnGap).kind,
      ValueKind.normal,
    );
  });

  test('vertical-align lengths, text-indent keywords and cursor fallbacks', () {
    expect(value('vertical-align', '-2px', Prop.verticalAlign).px, -2);
    expect(value('vertical-align', '-0.125em', Prop.verticalAlign).em, -0.125);
    expect(value('text-indent', '2em hanging', Prop.textIndent).em, 2);
    expect(
      value('cursor', 'url(x.cur) 2 2, pointer', Prop.cursor).number.toInt(),
      Kw.pointer,
    );
    expect(value('border-spacing', '2px 4px', Prop.borderSpacing).px, 2);
    final outline = parser.expand('outline', '1px auto red');
    expect(outline, isNotNull);
  });
}
