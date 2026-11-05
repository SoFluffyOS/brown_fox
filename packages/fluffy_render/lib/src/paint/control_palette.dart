import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';

/// The colours Chrome on Linux draws a form control in: its field, its
/// border, the accent of what is checked or filled, and the mark drawn on
/// the accent, for a light or dark scheme, enabled or disabled, following
/// `accent-color`.
final class ControlPalette {
  const ControlPalette({
    required this.background,
    required this.border,
    required this.accent,
    required this.mark,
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
    );
  }

  static const ControlPalette _light = ControlPalette(
    background: 0xFFFFFFFF,
    border: 0xFF767676,
    accent: 0xFF0075FF,
    mark: 0xFFFFFFFF,
  );
  static const ControlPalette _lightDisabled = ControlPalette(
    background: 0xFFF8F8F8,
    border: 0xFFD1D1D1,
    accent: 0xFFD1D1D1,
    mark: 0xFFF8F8F8,
  );
  static const ControlPalette _dark = ControlPalette(
    background: 0xFF3B3B3B,
    border: 0xFF858585,
    accent: 0xFF99C8FF,
    mark: 0xFF3B3B3B,
  );
  static const ControlPalette _darkDisabled = ControlPalette(
    background: 0xFF3B3B3B,
    border: 0xFF626262,
    accent: 0xFF757575,
    mark: 0xFF3B3B3B,
  );

  final int background;
  final int border;
  final int accent;
  final int mark;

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
