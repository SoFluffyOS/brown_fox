import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  final atoms = AtomTable();
  final parser = DeclarationParser(atoms);

  Map<int, CssValue> expand(String name, String value) {
    final result = parser.expand(name, value);
    expect(result, isNotNull, reason: '$name: $value');
    return {
      for (final item in result ?? <LonghandValue>[]) item.prop: item.value,
    };
  }

  group('longhands', () {
    test('keywords are validated against the property', () {
      expect(expand('display', 'flex')[Prop.display]?.number, Kw.flex);
      expect(parser.expand('display', 'banana'), isNull);
      expect(parser.expand('position', 'block'), isNull);
    });

    test('lengths, auto and none follow each grammar', () {
      expect(expand('width', 'auto')[Prop.width]?.kind, ValueKind.auto);
      expect(expand('max-width', 'none')[Prop.maxWidth]?.kind, ValueKind.none);
      expect(parser.expand('padding-left', '-1px'), isNull);
      expect(expand('margin-left', '-1px')[Prop.marginLeft]?.px, -1);
      expect(parser.expand('width', 'banana'), isNull);
      expect(expand('width', 'fit-content')[Prop.width]?.number, Kw.fitContent);
      expect(expand('width', 'MAX-content')[Prop.width]?.number, Kw.maxContent);
    });

    test('font-size keywords and percentages', () {
      expect(expand('font-size', 'large')[Prop.fontSize]?.px, 18);
      expect(expand('font-size', '150%')[Prop.fontSize]?.em, 1.5);
      expect(expand('font-size', '2em')[Prop.fontSize]?.em, 2);
    });

    test('font-weight and line-height', () {
      expect(expand('font-weight', 'bold')[Prop.fontWeight]?.number, 700);
      expect(expand('font-weight', '600')[Prop.fontWeight]?.number, 600);
      expect(
        expand('font-weight', 'bolder')[Prop.fontWeight]?.kind,
        ValueKind.keyword,
      );
      expect(
        expand('line-height', '1.5')[Prop.lineHeight]?.kind,
        ValueKind.number,
      );
      expect(expand('line-height', '24px')[Prop.lineHeight]?.px, 24);
      expect(expand('line-height', '150%')[Prop.lineHeight]?.em, 1.5);
    });

    test('colors including currentcolor and opacity clamping', () {
      expect(expand('color', '#f00')[Prop.color]?.number, 0xFFFF0000);
      expect(
        expand('border-top-color', 'currentColor')[Prop.borderTopColor]?.kind,
        ValueKind.currentColor,
      );
      expect(expand('opacity', '2')[Prop.opacity]?.number, 1);
      expect(expand('opacity', '50%')[Prop.opacity]?.number, 0.5);
    });

    test('global keywords apply to shorthands too', () {
      final all = expand('margin', 'inherit');
      expect(all.length, 4);
      expect(
        all.values.every((value) => value.kind == ValueKind.inherit),
        isTrue,
      );
      expect(expand('color', 'initial')[Prop.color]?.kind, ValueKind.initial);
    });
  });

  group('shorthands', () {
    test('margin expands one to four values', () {
      var values = expand('margin', '1px');
      expect(values[Prop.marginTop]?.px, 1);
      expect(values[Prop.marginLeft]?.px, 1);
      values = expand('margin', '1px 2px');
      expect(values[Prop.marginTop]?.px, 1);
      expect(values[Prop.marginRight]?.px, 2);
      expect(values[Prop.marginBottom]?.px, 1);
      expect(values[Prop.marginLeft]?.px, 2);
      values = expand('margin', '1px 2px 3px');
      expect(values[Prop.marginBottom]?.px, 3);
      expect(values[Prop.marginLeft]?.px, 2);
      values = expand('margin', '1px 2px 3px 4px');
      expect(values[Prop.marginLeft]?.px, 4);
      values = expand('margin', '0 auto');
      expect(values[Prop.marginLeft]?.kind, ValueKind.auto);
      expect(parser.expand('margin', '1px 2px 3px 4px 5px'), isNull);
    });

    test('a calc() that may come out positive is kept where negatives are '
        'not', () {
      final height = expand('max-height', 'calc(100vh - 98px)');
      expect(height[Prop.maxHeight]?.vh, 100);
      expect(height[Prop.maxHeight]?.px, -98);
      expect(expand('padding', 'calc(2em - 4px)')[Prop.paddingTop]?.em, 2);
      expect(parser.expand('max-height', 'calc(-1px - 2em)'), isNull);
    });

    test('padding rejects negatives', () {
      expect(parser.expand('padding', '-1px'), isNull);
      expect(expand('padding-inline', '4px 8px')[Prop.paddingRight]?.px, 8);
    });

    test('border takes width, style and color in any order', () {
      final values = expand('border', 'solid #00f 2px');
      for (final side in ['Top', 'Right', 'Bottom', 'Left']) {
        final width = PropertyTable.idOf('border-${side.toLowerCase()}-width');
        final style = PropertyTable.idOf('border-${side.toLowerCase()}-style');
        final color = PropertyTable.idOf('border-${side.toLowerCase()}-color');
        expect(values[width]?.px, 2);
        expect(values[style]?.number, Kw.solid);
        expect(values[color]?.number, 0xFF0000FF);
      }
      final single = expand('border-bottom', '1px dashed');
      expect(single.length, 3);
      expect(single[Prop.borderBottomStyle]?.number, Kw.dashed);
      expect(single[Prop.borderBottomColor]?.kind, ValueKind.currentColor);
      expect(parser.expand('border', '1px bogus red'), isNull);
    });

    test('border-radius and background', () {
      final radius = expand('border-radius', '4px 8px');
      expect(radius[Prop.borderTopLeftRadius]?.px, 4);
      expect(radius[Prop.borderTopRightRadius]?.px, 8);
      expect(radius[Prop.borderBottomRightRadius]?.px, 4);
      expect(
        expand('border-radius', '50%')[Prop.borderTopLeftRadius]?.percent,
        50,
      );
      expect(
        expand(
          'background',
          'url(a.png) no-repeat #123',
        )[Prop.backgroundColor]?.number,
        0xFF112233,
      );
      expect(expand('background', 'none')[Prop.backgroundColor]?.number, 0);
    });

    test('flex forms', () {
      var values = expand('flex', '1');
      expect(values[Prop.flexGrow]?.number, 1);
      expect(values[Prop.flexShrink]?.number, 1);
      expect(values[Prop.flexBasis]?.percent, closeTo(0, 1e-6));
      values = expand('flex', 'none');
      expect(values[Prop.flexGrow]?.number, 0);
      expect(values[Prop.flexShrink]?.number, 0);
      values = expand('flex', 'auto');
      expect(values[Prop.flexGrow]?.number, 1);
      expect(values[Prop.flexBasis]?.kind, ValueKind.auto);
      values = expand('flex', '2 3 100px');
      expect(values[Prop.flexGrow]?.number, 2);
      expect(values[Prop.flexShrink]?.number, 3);
      expect(values[Prop.flexBasis]?.px, 100);
      values = expand('flex', '1 200px');
      expect(values[Prop.flexBasis]?.px, 200);
      expect(parser.expand('flex', '1 2 3 4'), isNull);
    });

    test('flex-flow, gap, overflow, text-decoration, list-style', () {
      var values = expand('flex-flow', 'column wrap');
      expect(values[Prop.flexDirection]?.number, Kw.column);
      expect(values[Prop.flexWrap]?.number, Kw.wrap);
      values = expand('gap', '8px 16px');
      expect(values[Prop.rowGap]?.px, 8);
      expect(values[Prop.columnGap]?.px, 16);
      values = expand('overflow', 'hidden auto');
      expect(values[Prop.overflowX]?.number, Kw.hidden);
      expect(values[Prop.overflowY]?.number, Kw.auto);
      values = expand('text-decoration', 'underline line-through red');
      expect(
        values[Prop.textDecorationLine]?.number,
        DecorationLine.underline | DecorationLine.lineThrough,
      );
      expect(
        expand('text-decoration', 'none')[Prop.textDecorationLine]?.number,
        0,
      );
      expect(
        expand('list-style', 'square inside')[Prop.listStyleType]?.number,
        Kw.square,
      );
    });

    test('font shorthand', () {
      final values = expand(
        'font',
        'italic bold 14px/1.5 "Helvetica Neue", Arial',
      );
      expect(values[Prop.fontStyle]?.number, Kw.italic);
      expect(values[Prop.fontWeight]?.number, 700);
      expect(values[Prop.fontSize]?.px, 14);
      expect(values[Prop.lineHeight]?.number, 1.5);
      expect(values[Prop.fontFamily]?.kind, ValueKind.atom);
      expect(parser.expand('font', 'bold'), isNull);
    });

    test('font takes an oblique angle and a stretch before the size', () {
      final oblique = expand('font', 'oblique 10deg 12px Arial');
      expect(oblique[Prop.fontStyle]?.number, Kw.oblique);
      expect(oblique[Prop.fontSize]?.px, 12);
      final condensed = expand('font', 'condensed bold 13px a');
      expect(condensed[Prop.fontWeight]?.number, 700);
      expect(condensed[Prop.fontSize]?.px, 13);
    });

    test('unknown properties are ignored', () {
      expect(parser.expand('scroll-snap-type', 'x mandatory'), isNull);
      expect(parser.expand('-webkit-foo', '1'), isNull);
    });
  });

  group('animation shorthands', () {
    String raw(List<LonghandValue> values, int prop) {
      final value = values.firstWhere((v) => v.prop == prop).value;
      return atoms.resolve(value.number.toInt());
    }

    test('border-image keeps its value, also under the prefixed name', () {
      for (final name in const ['border-image', '-webkit-border-image']) {
        final values = expand(name, 'url("s.png") 0 35 0 0 repeat');
        final atom = values[Prop.borderImage]?.number.toInt() ?? -1;
        expect(atoms.resolve(atom), 'url("s.png") 0 35 0 0 repeat');
      }
    });

    test('animation splits into longhand lists', () {
      final values = parser.expand(
        'animation',
        'spin 2s linear 0.5s infinite alternate both',
      )!;
      expect(raw(values, Prop.animationName), 'spin');
      expect(raw(values, Prop.animationDuration), '2s');
      expect(raw(values, Prop.animationDelay), '0.5s');
      expect(raw(values, Prop.animationTimingFunction), 'linear');
      expect(raw(values, Prop.animationIterationCount), 'infinite');
      expect(raw(values, Prop.animationDirection), 'alternate');
      expect(raw(values, Prop.animationFillMode), 'both');
    });

    test('several animations keep their order', () {
      final values = parser.expand(
        'animation',
        'a 1s ease-in, b 3s cubic-bezier(0.1, 0.7, 1, 0.1) 1s 2',
      )!;
      expect(raw(values, Prop.animationName), 'a, b');
      expect(raw(values, Prop.animationDuration), '1s, 3s');
      expect(raw(values, Prop.animationIterationCount), '1, 2');
    });

    test('transition keeps properties, times and timing', () {
      final values = parser.expand(
        'transition',
        'opacity 0.3s ease-in-out 0.1s, transform 1s',
      )!;
      expect(raw(values, Prop.transitionProperty), 'opacity, transform');
      expect(raw(values, Prop.transitionDuration), '0.3s, 1s');
      expect(raw(values, Prop.transitionDelay), '0.1s, 0s');
      expect(raw(values, Prop.transitionTimingFunction), 'ease-in-out, ease');
    });
  });

  group('logical properties', () {
    test('the grid- prefixed gap names are the unprefixed ones', () {
      expect(expand('grid-row-gap', '2px')[Prop.rowGap]?.px, 2);
      expect(expand('grid-column-gap', '3px')[Prop.columnGap]?.px, 3);
      final both = expand('grid-gap', '4px 5px');
      expect(both[Prop.rowGap]?.px, 4);
      expect(both[Prop.columnGap]?.px, 5);
    });

    test('flow-relative names map to the physical sides', () {
      expect(expand('margin-inline-start', '7px')[Prop.marginLeft]?.px, 7);
      expect(expand('padding-block-end', '3px')[Prop.paddingBottom]?.px, 3);
      expect(expand('inset-inline-end', '2px')[Prop.right]?.px, 2);
      expect(expand('inline-size', '50px')[Prop.width]?.px, 50);
      expect(expand('min-block-size', '9px')[Prop.minHeight]?.px, 9);
      expect(
        expand('border-inline-start-width', '4px')[Prop.borderLeftWidth]?.px,
        4,
      );
    });

    test('inline and block shorthands cover both sides', () {
      final inset = expand('inset-block', '1px 2px');
      expect(inset[Prop.top]?.px, 1);
      expect(inset[Prop.bottom]?.px, 2);
      final border = expand('border-inline', '2px solid red');
      expect(border[Prop.borderLeftWidth]?.px, 2);
      expect(border[Prop.borderRightWidth]?.px, 2);
      expect(border.containsKey(Prop.borderTopWidth), isFalse);
    });
  });
}
