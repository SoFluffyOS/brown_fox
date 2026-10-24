/// Punycode (RFC 3492), for the host names `URL` stores as ASCII.
abstract final class Punycode {
  static const _base = 36;
  static const _tMin = 1;
  static const _tMax = 26;
  static const _skew = 38;
  static const _damp = 700;
  static const _initialBias = 72;
  static const _initialN = 128;

  /// [host] with every non-ASCII label turned into `xn--...`.
  static String hostToAscii(String host) => host
      .split('.')
      .map(
        (label) => switch (label.codeUnits.any((unit) => unit > 0x7F)) {
          true => 'xn--${encode(label.toLowerCase())}',
          false => label,
        },
      )
      .join('.');

  static int _adapt(int delta, int points, {required bool first}) {
    var value = switch (first) {
      true => delta ~/ _damp,
      false => delta ~/ 2,
    };
    value += value ~/ points;
    var k = 0;
    while (value > ((_base - _tMin) * _tMax) ~/ 2) {
      value ~/= _base - _tMin;
      k += _base;
    }
    return k + (((_base - _tMin + 1) * value) ~/ (value + _skew));
  }

  static String _digit(int value) => String.fromCharCode(
    switch (value < 26) {
      true => value + 97,
      false => value + 22,
    },
  );

  /// The Punycode form of [input] without the `xn--` prefix.
  static String encode(String input) {
    final points = input.runes.toList();
    final output = StringBuffer();
    for (final point in points) {
      if (point < 0x80) output.writeCharCode(point);
    }
    final basic = output.length;
    var handled = basic;
    if (basic > 0) output.write('-');
    var n = _initialN;
    var delta = 0;
    var bias = _initialBias;
    while (handled < points.length) {
      var next = 0x7FFFFFFF;
      for (final point in points) {
        if (point >= n && point < next) next = point;
      }
      delta += (next - n) * (handled + 1);
      n = next;
      for (final point in points) {
        if (point < n) delta++;
        if (point != n) continue;
        var q = delta;
        for (var k = _base; ; k += _base) {
          final threshold = switch (k <= bias) {
            true => _tMin,
            false => switch (k >= bias + _tMax) {
              true => _tMax,
              false => k - bias,
            },
          };
          if (q < threshold) break;
          output.write(
            _digit(threshold + (q - threshold) % (_base - threshold)),
          );
          q = (q - threshold) ~/ (_base - threshold);
        }
        output.write(_digit(q));
        bias = _adapt(delta, handled + 1, first: handled == basic);
        delta = 0;
        handled++;
      }
      delta++;
      n++;
    }
    return output.toString();
  }
}
