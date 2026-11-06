/// Keeps the numbers handed to the text engine finite.
///
/// The text engine keeps the paragraphs it shaped in a cache keyed by their
/// text, styles and boxes. A key holding a number that is no number never
/// equals itself, so when the cache lets that paragraph go it searches for
/// it without end and the page freezes. Every size, spacing and box given to
/// a native paragraph passes through [NativeNumber.finite] first.
abstract final class NativeNumber {
  /// [value], or [fallback] when it is no number or infinite.
  static double finite(double value, [double fallback = 0]) =>
      switch (value.isFinite) {
        true => value,
        false => fallback,
      };

  /// [value] when it is finite or `null`, else `null`: the text engine's own
  /// default stands in.
  static double? finiteOrNull(double? value) => switch (value) {
    final number? when number.isFinite => number,
    _ => null,
  };
}
