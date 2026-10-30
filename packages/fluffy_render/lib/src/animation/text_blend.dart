import 'package:fluffy_css/fluffy_css.dart';

/// Blends two values kept as text, such as `translate: -50% -100%` and
/// `translate: -50% -60%` or two `inset()` clip paths, number by number:
/// both must be written alike, the same words around numbers of the same
/// units. `none` of an individual transform blends as the identity written
/// the way the other end is.
abstract final class TextBlend {
  static final RegExp _number = RegExp(
    r'[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?([a-z%]*)',
    caseSensitive: false,
  );

  /// The text [t] of the way from [from] to [to] (`null` for `none`), or
  /// `null` when the two do not blend.
  static String? blend(int prop, String? from, String? to, double t) {
    if (from == null && to == null) return null;
    final start = from ?? _identity(prop, to ?? '');
    final end = to ?? _identity(prop, from ?? '');
    if (start == null || end == null) return null;
    final startParts = _parts(start);
    final endParts = _parts(end);
    if (startParts.words.length != endParts.words.length) return null;
    for (var index = 0; index < startParts.words.length; index++) {
      final same =
          startParts.words[index].trim().toLowerCase() ==
          endParts.words[index].trim().toLowerCase();
      if (!same) return null;
    }
    final out = StringBuffer();
    for (var index = 0; index < startParts.numbers.length; index++) {
      out.write(startParts.words[index]);
      final (a, aUnit) = startParts.numbers[index];
      final (b, bUnit) = endParts.numbers[index];
      final unit = switch ((aUnit, bUnit)) {
        _ when aUnit == bUnit => aUnit,
        ('', _) when a == 0 => bUnit,
        (_, '') when b == 0 => aUnit,
        _ => null,
      };
      if (unit == null) return null;
      // A length of nothing is written in pixels, as Chrome computes it.
      final written = switch ((unit, prop == Prop.translate)) {
        ('', true) => 'px',
        _ => unit,
      };
      out.write('${_short(a + (b - a) * t)}$written');
    }
    out.write(startParts.words.last);
    return out.toString();
  }

  static ({List<String> words, List<(double, String)> numbers}) _parts(
    String text,
  ) {
    final words = <String>[];
    final numbers = <(double, String)>[];
    var at = 0;
    for (final match in _number.allMatches(text)) {
      // A number inside a name, such as `translate3d`, is part of the word.
      final glued =
          match.start > 0 &&
          RegExp(r'[a-z\-]', caseSensitive: false).hasMatch(
            text[match.start - 1],
          );
      if (glued) continue;
      words.add(text.substring(at, match.start));
      final unitText = match.group(1) ?? '';
      final numberText = match.group(0) ?? '0';
      final value =
          double.tryParse(
            numberText.substring(0, numberText.length - unitText.length),
          ) ??
          0;
      numbers.add((value, unitText.toLowerCase()));
      at = match.end;
    }
    words.add(text.substring(at));
    return (words: words, numbers: numbers);
  }

  /// `none` of [prop] written the way [other] is, or `null` when it has no
  /// such writing.
  static String? _identity(int prop, String other) {
    if (prop == Prop.clipPath) return null;
    return other.replaceAllMapped(_number, (match) {
      final unit = match.group(1) ?? '';
      final zeroes = prop == Prop.translate || unit.isNotEmpty;
      if (prop == Prop.scale) {
        return switch (unit) {
          '%' => '100%',
          _ => '1',
        };
      }
      if (prop == Prop.rotate && unit.isEmpty) return match.group(0) ?? '';
      return switch (zeroes) {
        true => '0$unit',
        false => match.group(0) ?? '',
      };
    });
  }

  static String _short(double value) {
    final rounded = (value * 10000).roundToDouble() / 10000;
    if (rounded == rounded.roundToDouble()) return '${rounded.round()}';
    return '$rounded';
  }
}
