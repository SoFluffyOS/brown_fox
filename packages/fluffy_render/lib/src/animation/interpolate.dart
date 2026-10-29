import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// Blending of CSS values for transitions and animations.
abstract final class Interpolate {
  /// The properties that can animate: lengths, numbers, colors and
  /// `transform`.
  static final List<int> animatable = _findAnimatable();

  static List<int> _findAnimatable() {
    const grammars = {
      Grammar.color,
      Grammar.length,
      Grammar.lengthNonNegative,
      Grammar.lengthAuto,
      Grammar.lengthNone,
      Grammar.borderWidth,
      Grammar.number,
      Grammar.integer,
      Grammar.nonNegativeNumber,
      Grammar.opacity,
      Grammar.fontSize,
      Grammar.fontWeight,
      Grammar.letterSpacing,
      Grammar.flexBasis,
    };
    return [
      for (var prop = 0; prop < PropertyTable.infos.length; prop++)
        if (grammars.contains(PropertyTable.infos[prop].grammar) ||
            prop == Prop.transform)
          prop,
    ];
  }

  /// The value [prop] has in [style] as something that can be blended, or
  /// `null` when it cannot be.
  static CssValue? of(ComputedStyle style, int prop) {
    switch (style.kindOf(prop)) {
      case ValueKind.length:
        final percent = style.numberOf(prop);
        final px = style.pxOf(prop);
        if (px == 0 && percent != 0 && style.percentOf(prop) != percent) {
          return null;
        }
        return CssValue(ValueKind.length, percent: percent, px: px);
      case ValueKind.number:
        return CssValue.number(style.numberOf(prop));
      case ValueKind.color:
        return CssValue.color(style.numberOf(prop).toInt());
      // `normal` spacing blends as no spacing at all.
      case ValueKind.keyword
          when prop == Prop.letterSpacing || prop == Prop.wordSpacing:
        return const CssValue.px(0);
      case ValueKind.atom when prop == Prop.transform:
        return CssValue(ValueKind.atom, number: style.numberOf(prop));
      case ValueKind.none when prop == Prop.transform:
        return CssValue.none;
    }
    return null;
  }

  static bool same(CssValue a, CssValue b) =>
      a.kind == b.kind &&
      a.number == b.number &&
      a.percent == b.percent &&
      a.px == b.px &&
      a.em == b.em &&
      a.rem == b.rem &&
      a.vw == b.vw &&
      a.vh == b.vh;

  /// The value [t] of the way from [from] to [to]; values that cannot blend
  /// switch at the halfway point.
  static CssValue lerp(
    int prop,
    CssValue from,
    CssValue to,
    double t,
    AtomTable atoms,
  ) {
    final spacing = prop == Prop.letterSpacing || prop == Prop.wordSpacing;
    if (spacing &&
        (from.kind == ValueKind.keyword || to.kind == ValueKind.keyword)) {
      // `normal` blends as no spacing at all.
      CssValue asLength(CssValue value) => switch (value.kind) {
        ValueKind.keyword => const CssValue.px(0),
        _ => value,
      };
      return lerp(prop, asLength(from), asLength(to), t, atoms);
    }
    if (from.kind == ValueKind.length &&
        to.kind == ValueKind.length &&
        from.math == null &&
        to.math == null) {
      double mix(double a, double b) => a + (b - a) * t;
      return CssValue(
        ValueKind.length,
        percent: mix(from.percent, to.percent),
        px: mix(from.px, to.px),
        em: mix(from.em, to.em),
        rem: mix(from.rem, to.rem),
        vw: mix(from.vw, to.vw),
        vh: mix(from.vh, to.vh),
      );
    }
    if (from.kind == ValueKind.number && to.kind == ValueKind.number) {
      return CssValue.number(from.number + (to.number - from.number) * t);
    }
    if (from.kind == ValueKind.color && to.kind == ValueKind.color) {
      return CssValue.color(_color(from.number.toInt(), to.number.toInt(), t));
    }
    if (prop == Prop.transform) {
      final a = _text(from, atoms);
      final b = _text(to, atoms);
      final blended = _transform(a, b, t);
      if (blended != null) {
        return CssValue(
          ValueKind.atom,
          number: atoms.intern(blended) * 1.0,
        );
      }
    }
    return switch (t < 0.5) {
      true => from,
      false => to,
    };
  }

  static int _color(int from, int to, double t) {
    int channel(int shift) {
      final a = (from >> shift) & 0xFF;
      final b = (to >> shift) & 0xFF;
      return (a + (b - a) * t).round().clamp(0, 255);
    }

    return (channel(24) << 24) |
        (channel(16) << 16) |
        (channel(8) << 8) |
        channel(0);
  }

  static String _text(CssValue value, AtomTable atoms) =>
      switch (value.kind == ValueKind.atom) {
        true => atoms.resolve(value.number.toInt()),
        false => 'none',
      };

  static final RegExp _function = RegExp(r'([a-zA-Z0-9]+)\(([^)]*)\)');
  static final RegExp _argument = RegExp(
    r'([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-z%]*)',
  );

  static List<(String, List<(double, String)>)> _functions(String text) {
    if (text.trim().toLowerCase() == 'none') return const [];
    return [
      for (final match in _function.allMatches(text))
        (
          (match.group(1) ?? '').toLowerCase(),
          [
            for (final arg in _argument.allMatches(match.group(2) ?? ''))
              (double.tryParse(arg.group(1) ?? '') ?? 0, arg.group(2) ?? ''),
          ],
        ),
    ];
  }

  static double _identity(String name) => switch (name) {
    'scale' || 'scalex' || 'scaley' || 'scale3d' => 1,
    _ => 0,
  };

  /// Blends two transform lists function by function when they line up,
  /// treating `none` as the identity; `null` when they do not.
  static String? _transform(String a, String b, double t) {
    var left = _functions(a);
    var right = _functions(b);
    if (left.isEmpty && right.isNotEmpty) {
      left = [
        for (final (name, args) in right)
          (name, [for (final (_, unit) in args) (_identity(name), unit)]),
      ];
    }
    if (right.isEmpty && left.isNotEmpty) {
      right = [
        for (final (name, args) in left)
          (name, [for (final (_, unit) in args) (_identity(name), unit)]),
      ];
    }
    if (left.length != right.length || left.isEmpty) return null;
    final parts = <String>[];
    for (var index = 0; index < left.length; index++) {
      final (name, first) = left[index];
      final (otherName, second) = right[index];
      if (name != otherName || first.length != second.length) return null;
      final values = <String>[];
      for (var at = 0; at < first.length; at++) {
        final (x, unitA) = first[at];
        final (y, unitB) = second[at];
        final unit = switch (unitA.isEmpty) {
          true => unitB,
          false => unitA,
        };
        if (unitA.isNotEmpty && unitB.isNotEmpty && unitA != unitB) {
          return null;
        }
        values.add('${(x + (y - x) * t).toStringAsFixed(4)}$unit');
      }
      parts.add('$name(${values.join(', ')})');
    }
    return parts.join(' ');
  }
}
