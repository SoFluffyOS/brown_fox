/// The parts of `window.open`'s features string the engine honours
/// (HTML, "tokenize the features argument").
final class WindowFeatures {
  const WindowFeatures({this.noOpener = false, this.noReferrer = false});

  /// Reads [text]: `name=value` pairs split by commas or white space, where
  /// a bare name, `yes`, `true` or a number other than 0 turns it on.
  factory WindowFeatures.parse(String text) {
    var noOpener = false;
    var noReferrer = false;
    for (final pair in text.toLowerCase().split(RegExp(r'[\s,]+'))) {
      if (pair.isEmpty) continue;
      final equals = pair.indexOf('=');
      final (name, value) = switch (equals < 0) {
        true => (pair, ''),
        false => (pair.substring(0, equals), pair.substring(equals + 1)),
      };
      final on = _isOn(value);
      if (name == 'noopener') noOpener = on;
      if (name == 'noreferrer') noReferrer = on;
    }
    return WindowFeatures(
      noOpener: noOpener || noReferrer,
      noReferrer: noReferrer,
    );
  }

  /// The new window gets no `window.opener`; the engine gives none in any
  /// case.
  final bool noOpener;

  /// The new window's request carries no `Referer`.
  final bool noReferrer;

  static bool _isOn(String value) {
    if (value.isEmpty || value == 'yes' || value == 'true') return true;
    final digits = RegExp(r'^[-+]?\d+').stringMatch(value);
    if (digits == null) return false;
    return int.parse(digits) != 0;
  }
}
