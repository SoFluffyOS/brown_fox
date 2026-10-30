/// The `font-display` descriptor of an `@font-face`: how long text waits for
/// the font, and how long after that the font may still replace the fallback.
enum FontDisplay {
  auto,
  block,
  swap,
  fallback,
  optional;

  /// The value [text] names, `auto` for anything else, as the descriptor's
  /// initial value.
  static FontDisplay parse(String text) {
    final word = text.trim().toLowerCase();
    for (final value in values) {
      if (value.name == word) return value;
    }
    return auto;
  }

  /// The period a font that began loading [elapsedMs] ago is in.
  ///
  /// The limits are Chrome's, counted from the request: a short block of
  /// 100 ms, a long one of 3 seconds, and 2 seconds for `auto`, which
  /// Chrome measured so. `swap` has no block at all.
  FontPeriod periodAt(int elapsedMs) => switch (this) {
    auto => switch (elapsedMs < autoLimitMs) {
      true => FontPeriod.block,
      false => FontPeriod.swap,
    },
    block => switch (elapsedMs < longLimitMs) {
      true => FontPeriod.block,
      false => FontPeriod.swap,
    },
    swap => FontPeriod.swap,
    fallback => switch (elapsedMs) {
      < shortLimitMs => FontPeriod.block,
      < longLimitMs => FontPeriod.swap,
      _ => FontPeriod.failure,
    },
    optional => switch (elapsedMs < shortLimitMs) {
      true => FontPeriod.block,
      false => FontPeriod.failure,
    },
  };

  /// The time, counted from the request, at which the period that
  /// [elapsedMs] is in ends, or `null` when it lasts for good.
  int? nextChangeMs(int elapsedMs) => switch (this) {
    auto when elapsedMs < autoLimitMs => autoLimitMs,
    block when elapsedMs < longLimitMs => longLimitMs,
    fallback when elapsedMs < shortLimitMs => shortLimitMs,
    fallback when elapsedMs < longLimitMs => longLimitMs,
    optional when elapsedMs < shortLimitMs => shortLimitMs,
    _ => null,
  };

  static const shortLimitMs = 100;
  static const longLimitMs = 3000;
  static const autoLimitMs = 2000;
}

/// Where a web font stands in its display schedule.
enum FontPeriod {
  /// The text takes the fallback's room and is not drawn.
  block,

  /// The fallback is drawn; the font replaces it when it arrives.
  swap,

  /// The fallback is drawn for good: a font that arrives now waits for the
  /// next load.
  failure,
}
