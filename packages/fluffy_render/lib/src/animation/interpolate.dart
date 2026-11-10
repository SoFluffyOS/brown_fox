import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/animation/position_blend.dart';
import 'package:fluffy_render/src/animation/text_blend.dart';
import 'package:fluffy_render/src/layout/layout.dart';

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
        if ((grammars.contains(PropertyTable.infos[prop].grammar) ||
                prop == Prop.transform ||
                positions.contains(prop)) &&
            !_scrollSnapSpacing(prop))
          prop,
    ];
  }

  /// Whether [prop] is a `scroll-padding-*` or `scroll-margin-*`, which
  /// Chrome starts no transition for (DOM sweep check
  /// layout.trans.sh.scroll.margin).
  static bool _scrollSnapSpacing(int prop) =>
      prop >= Prop.scrollPaddingTop && prop <= Prop.scrollMarginLeft;

  /// The value [prop] has in [style] as something that can be blended, or
  /// `null` when it cannot be.
  static CssValue? of(ComputedStyle style, int prop) {
    if (_scrollSnapSpacing(prop)) return null;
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
      // An unwritten position is the start of the box, which is how the
      // blend reads `none`.
      case ValueKind.unset when positions.contains(prop):
        return CssValue.none;
      case ValueKind.atom when prop == Prop.transform || _texts.contains(prop):
        return CssValue(ValueKind.atom, number: style.numberOf(prop));
      case ValueKind.none when prop == Prop.transform || _texts.contains(prop):
        return CssValue.none;
    }
    return null;
  }

  /// Properties kept as text that blend number by number when both ends
  /// are written the same way: the individual transforms and `clip-path`.
  static const Set<int> _texts = {
    Prop.translate,
    Prop.rotate,
    Prop.scale,
    Prop.clipPath,
    Prop.backgroundPosition,
    Prop.maskPosition,
  };

  /// The position and axis a longhand of one axis names, such as
  /// `background-position-x`, or `null` for any other name.
  static (int, String)? axisOf(String name) => switch (name) {
    'background-position-x' => (Prop.backgroundPosition, 'x'),
    'background-position-y' => (Prop.backgroundPosition, 'y'),
    '-webkit-mask-position-x' => (Prop.maskPosition, 'x'),
    '-webkit-mask-position-y' => (Prop.maskPosition, 'y'),
    _ => null,
  };

  /// The name of the longhand of [axis] of the position [prop].
  static String axisName(int prop, String axis) => switch (prop) {
    Prop.maskPosition => '-webkit-mask-position-$axis',
    _ => 'background-position-$axis',
  };

  /// The properties kept as a position, which Chrome transitions as an x
  /// and a y longhand each.
  static const Set<int> positions = {
    Prop.backgroundPosition,
    Prop.maskPosition,
  };

  static bool same(CssValue a, CssValue b) =>
      a.kind == b.kind &&
      a.number == b.number &&
      a.percent == b.percent &&
      a.px == b.px &&
      a.em == b.em &&
      a.rem == b.rem &&
      a.vw == b.vw &&
      a.vh == b.vh &&
      a.ch == b.ch &&
      a.ex == b.ex;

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
        ch: mix(from.ch, to.ch),
        ex: mix(from.ex, to.ex),
      );
    }
    if (from.kind == ValueKind.number && to.kind == ValueKind.number) {
      return CssValue.number(from.number + (to.number - from.number) * t);
    }
    if (from.kind == ValueKind.color && to.kind == ValueKind.color) {
      return CssValue.color(_color(from.number.toInt(), to.number.toInt(), t));
    }
    if (positions.contains(prop)) {
      final blended = PositionBlend.blend(
        _textOrNull(from, atoms),
        _textOrNull(to, atoms),
        t,
      );
      if (blended != null) {
        return CssValue(ValueKind.atom, number: atoms.intern(blended) * 1.0);
      }
    } else if (_texts.contains(prop)) {
      final blended = TextBlend.blend(
        prop,
        _textOrNull(from, atoms),
        _textOrNull(to, atoms),
        t,
      );
      if (blended != null) {
        return CssValue(ValueKind.atom, number: atoms.intern(blended) * 1.0);
      }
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

  static String? _textOrNull(CssValue value, AtomTable atoms) =>
      switch (value.kind == ValueKind.atom) {
        true => atoms.resolve(value.number.toInt()),
        false => null,
      };

  static String _text(CssValue value, AtomTable atoms) =>
      switch (value.kind == ValueKind.atom) {
        true => atoms.resolve(value.number.toInt()),
        false => 'none',
      };

  /// Blends two transform lists as CSS Transforms 2 does, `none` as the
  /// identity; `null` when the blend needs the box to be written out.
  static String? _transform(String a, String b, double t) {
    final from = TransformList.parse(a);
    final to = TransformList.parse(b);
    if (from == null || to == null) return null;
    return TransformList.lerp(from, to, t).toCss();
  }
}
