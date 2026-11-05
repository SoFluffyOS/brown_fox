import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';

/// The colours Chrome on Linux draws a form control in: its field, its
/// border, the accent of what is checked or filled, and the mark drawn on
/// the accent, and a range's track, for a light or dark scheme, enabled or disabled, following
/// `accent-color`.
final class ControlPalette {
  const ControlPalette({
    required this.background,
    required this.border,
    required this.accent,
    required this.mark,
    required this.track,
    required this.trackEdge,
    required this.trackAccent,
    required this.meterEdge,
    required this.meterGood,
    required this.meterFair,
    required this.meterPoor,
  });

  /// The palette of a control in [style], [dark] or light, [disabled] or
  /// not.
  factory ControlPalette.of(
    ComputedStyle style, {
    required bool dark,
    required bool disabled,
  }) {
    final base = switch ((dark, disabled)) {
      (false, false) => _light,
      (false, true) => _lightDisabled,
      (true, false) => _dark,
      (true, true) => _darkDisabled,
    };
    final custom =
        !disabled && style.kindOf(Prop.accentColor) == ValueKind.color;
    if (!custom) return base;
    final accent = style.numberOf(Prop.accentColor).toInt() | 0xFF000000;
    return ControlPalette(
      background: base.background,
      border: base.border,
      accent: accent,
      mark: markOn(accent),
      track: base.track,
      trackEdge: base.trackEdge,
      trackAccent: accent,
      meterEdge: base.meterEdge,
      meterGood: base.meterGood,
      meterFair: base.meterFair,
      meterPoor: base.meterPoor,
    );
  }

  static const ControlPalette _light = ControlPalette(
    background: 0xFFFFFFFF,
    border: 0xFF767676,
    accent: 0xFF0075FF,
    mark: 0xFFFFFFFF,
    track: 0xFFEFEFEF,
    trackEdge: 0x80767676,
    trackAccent: 0xFF0075FF,
    meterEdge: 0xFFCBCBCB,
    meterGood: 0xFF107C10,
    meterFair: 0xFFFFB900,
    meterPoor: 0xFFD83B01,
  );
  static const ControlPalette _lightDisabled = ControlPalette(
    background: 0xFFF8F8F8,
    border: 0xFFD1D1D1,
    accent: 0xFFD1D1D1,
    mark: 0xFFF8F8F8,
    track: 0xFFFAFAFA,
    trackEdge: 0x4D767676,
    trackAccent: 0xFFCBCBCB,
    meterEdge: 0xFFCBCBCB,
    meterGood: 0xFF107C10,
    meterFair: 0xFFFFB900,
    meterPoor: 0xFFD83B01,
  );
  static const ControlPalette _dark = ControlPalette(
    background: 0xFF3B3B3B,
    border: 0xFF858585,
    accent: 0xFF99C8FF,
    mark: 0xFF3B3B3B,
    track: 0xFF3B3B3B,
    trackEdge: 0xFF858585,
    trackAccent: 0xFF99C8FF,
    meterEdge: 0xFF858585,
    meterGood: 0xFF74B374,
    meterFair: 0xFFF2C812,
    meterPoor: 0xFFE98F6D,
  );
  static const ControlPalette _darkDisabled = ControlPalette(
    background: 0xFF3B3B3B,
    border: 0xFF626262,
    accent: 0xFF757575,
    mark: 0xFF3B3B3B,
    track: 0xFF363636,
    trackEdge: 0xFF626262,
    trackAccent: 0xFF757575,
    meterEdge: 0xFF858585,
    meterGood: 0xFF74B374,
    meterFair: 0xFFF2C812,
    meterPoor: 0xFFE98F6D,
  );

  final int background;
  final int border;
  final int accent;
  final int mark;

  /// The groove of a range, the edge drawn around it over what fills it,
  /// and the fill up to the thumb and the thumb.
  final int track;
  final int trackEdge;
  final int trackAccent;

  /// A meter's border and its fill for an optimum value, a suboptimum one
  /// and an even less good one.
  final int meterEdge;
  final int meterGood;
  final int meterFair;
  final int meterPoor;

  /// The mark drawn on an [accent] the page chose: white, or black where
  /// black reads better on it.
  static int markOn(int accent) {
    final luminance = _luminance(accent);
    final onWhite = 1.05 / (luminance + 0.05);
    final onBlack = (luminance + 0.05) / 0.05;
    return switch (onBlack > onWhite) {
      true => 0xFF000000,
      false => 0xFFFFFFFF,
    };
  }

  static double _luminance(int color) {
    double channel(int shift) {
      final value = ((color >> shift) & 0xFF) / 255;
      return switch (value <= 0.03928) {
        true => value / 12.92,
        false => math.pow((value + 0.055) / 1.055, 2.4).toDouble(),
      };
    }

    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0);
  }
}
