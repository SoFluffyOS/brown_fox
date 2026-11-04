import 'package:flutter/painting.dart';

/// The style sheet that gives a document a host's text style: its color,
/// size, line height, family and weight on the root, and no margin around
/// the body, so the page starts where the widget does.
abstract final class TextStyleSheet {
  static String of(TextStyle style) {
    final declarations = <String>[
      if (style.color case final color?) 'color: ${cssColor(color)}',
      if (style.fontSize case final size?) 'font-size: ${_number(size)}px',
      if (style.height case final height?) 'line-height: ${_number(height)}',
      if (_families(style) case final families?) 'font-family: $families',
      if (style.fontWeight case final weight?) 'font-weight: ${weight.value}',
      if (style.fontStyle == FontStyle.italic) 'font-style: italic',
      if (style.letterSpacing case final spacing?)
        'letter-spacing: ${_number(spacing)}px',
    ];
    return 'html { ${declarations.join('; ')} } body { margin: 0 }';
  }

  static String? _families(TextStyle style) {
    final names = [?style.fontFamily, ...?style.fontFamilyFallback];
    if (names.isEmpty) return null;
    return names.map((name) => '"${name.replaceAll('"', r'\"')}"').join(', ');
  }

  /// [color] as CSS.
  static String cssColor(Color color) {
    int channel(double value) => (value * 255).round().clamp(0, 255);
    final red = channel(color.r);
    final green = channel(color.g);
    final blue = channel(color.b);
    if (color.a >= 1) return 'rgb($red, $green, $blue)';
    return 'rgba($red, $green, $blue, ${_number(color.a)})';
  }

  static String _number(double value) {
    final rounded = (value * 1000).round() / 1000;
    if (rounded == rounded.roundToDouble()) return rounded.round().toString();
    return rounded.toString();
  }
}
