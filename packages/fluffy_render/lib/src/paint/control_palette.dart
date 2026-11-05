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
  /// not, [pressed] or not. Chrome draws no other look under the mouse.
  factory ControlPalette.of(
    ComputedStyle style, {
    required bool dark,
    required bool disabled,
    bool pressed = false,
  }) {
    final base = switch ((dark, disabled, pressed)) {
      (false, false, false) => _light,
      (false, false, true) => _lightPressed,
      (false, true, _) => _lightDisabled,
      (true, false, false) => _dark,
      (true, false, true) => _darkPressed,
      (true, true, _) => _darkDisabled,
    };
    final custom =
        !disabled && style.kindOf(Prop.accentColor) == ValueKind.color;
    if (!custom) return base;
    final chosen = style.numberOf(Prop.accentColor).toInt() | 0xFF000000;
    final accent = switch (pressed) {
      true => pressedAccent(chosen),
      false => chosen,
    };
    // A range in a colour the page chose keeps its light groove in a dark
    // scheme.
    final groove = switch (pressed) {
      true => _lightPressed,
      false => _light,
    };
    return ControlPalette(
      background: base.background,
      border: base.border,
      accent: accent,
      mark: markOn(accent),
      track: groove.track,
      trackEdge: groove.trackEdge,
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
  static const ControlPalette _lightPressed = ControlPalette(
    background: 0xFFFFFFFF,
    border: 0xFF8D8D8D,
    accent: 0xFF3793FF,
    mark: 0xFFFFFFFF,
    track: 0xFFF5F5F5,
    trackEdge: 0x808D8D8D,
    trackAccent: 0xFF3793FF,
    meterEdge: 0xFFCBCBCB,
    meterGood: 0xFF107C10,
    meterFair: 0xFFFFB900,
    meterPoor: 0xFFD83B01,
  );
  static const ControlPalette _darkPressed = ControlPalette(
    background: 0xFF3B3B3B,
    border: 0xFF6E6E6E,
    accent: 0xFF61A9FF,
    mark: 0xFF3B3B3B,
    track: 0xFF3B3B3B,
    trackEdge: 0xFF6E6E6E,
    trackAccent: 0xFF61A9FF,
    meterEdge: 0xFF858585,
    meterGood: 0xFF74B374,
    meterFair: 0xFFF2C812,
    meterPoor: 0xFFE98F6D,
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

  /// What an [accent] the page chose turns into while its control is
  /// pressed: its lightness 0.11 up when the colour is dark, as Chrome
  /// tells dark from light by luminance, else 0.11 down.
  static int pressedAccent(int accent) {
    final red = ((accent >> 16) & 0xFF) / 255;
    final green = ((accent >> 8) & 0xFF) / 255;
    final blue = (accent & 0xFF) / 255;
    final high = math.max(red, math.max(green, blue));
    final low = math.min(red, math.min(green, blue));
    final lightness = (high + low) / 2;
    final chroma = high - low;
    final saturation = switch (chroma == 0) {
      true => 0.0,
      false => chroma / (1 - (2 * lightness - 1).abs()),
    };
    final hue = switch (chroma == 0) {
      true => 0.0,
      false when high == red => ((green - blue) / chroma) % 6,
      false when high == green => (blue - red) / chroma + 2,
      false => (red - green) / chroma + 4,
    };
    final isDark = _luminance(accent) < _luminanceMidpoint;
    final shifted =
        (lightness +
                switch (isDark) {
                  true => _pressedShift,
                  false => -_pressedShift,
                })
            .clamp(0.0, 1.0);
    final c = (1 - (2 * shifted - 1).abs()) * saturation;
    final x = c * (1 - (hue % 2 - 1).abs());
    final m = shifted - c / 2;
    final (r, g, b) = switch (hue.floor()) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    int channel(double value) => ((value + m) * 255).round().clamp(0, 255);
    return 0xFF000000 | channel(r) << 16 | channel(g) << 8 | channel(b);
  }

  static const double _pressedShift = 0.11;

  /// The luminance below which Chrome takes a colour for dark.
  static const double _luminanceMidpoint = 0.211692;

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
