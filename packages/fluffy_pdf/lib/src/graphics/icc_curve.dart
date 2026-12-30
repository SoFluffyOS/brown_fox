import 'dart:math' as math;
import 'dart:typed_data';

/// How one component of a profile relates to light.
final class IccCurve {
  const IccCurve._(this._table, this._values, this._kind);

  const IccCurve.gamma(double gamma)
    : this._(null, (gamma, 1, 0, 0, 0, 0, 0), 0);

  /// Samples from 0 to 1 at even distances.
  factory IccCurve.table(Float64List table) =>
      IccCurve._(table, (1, 1, 0, 0, 0, 0, 0), 0);

  static const IccCurve identity = IccCurve.gamma(1);

  final Float64List? _table;

  /// The parameters g, a, b, c, d, e and f of the ICC specification.
  final (double, double, double, double, double, double, double) _values;
  final int _kind;

  /// Reads the curve at [at]. Returns it and where it ends, or null if there
  /// is none.
  static (IccCurve, int)? read(ByteData data, int at) {
    if (at < 0 || at + 12 > data.lengthInBytes) return null;
    double fixed(int index) => data.getInt32(at + 12 + index * 4) / 65536;
    switch (data.getUint32(at)) {
      case 0x63757276: // curv
        final count = data.getUint32(at + 8);
        final end = at + 12 + count * 2;
        if (count > 65536 || end > data.lengthInBytes) return null;
        if (count == 0) return (identity, end);
        if (count == 1) {
          return (IccCurve.gamma(data.getUint16(at + 12) / 256), end);
        }
        final table = Float64List(count);
        for (var i = 0; i < count; i++) {
          table[i] = data.getUint16(at + 12 + i * 2) / 65535;
        }
        return (IccCurve.table(table), end);
      case 0x70617261: // para
        final kind = data.getUint16(at + 8);
        if (kind > 4) return null;
        final count = const [1, 3, 4, 5, 7][kind];
        final end = at + 12 + count * 4;
        if (end > data.lengthInBytes) return null;
        double value(int index, double other) => switch (index < count) {
          true => fixed(index),
          false => other,
        };
        final values = (
          value(0, 1),
          value(1, 1),
          value(2, 0),
          value(3, 0),
          value(4, 0),
          value(5, 0),
          value(6, 0),
        );
        return (IccCurve._(null, values, kind), end);
    }
    return null;
  }

  double call(double input) {
    final x = input.clamp(0.0, 1.0);
    if (_table case final table?) {
      final place = x * (table.length - 1);
      final low = place.floor();
      if (low >= table.length - 1) return table.last;
      return table[low] + (place - low) * (table[low + 1] - table[low]);
    }
    final (g, a, b, c, d, e, f) = _values;
    double power(double base) => switch (base > 0) {
      true => math.pow(base, g).toDouble(),
      false => 0,
    };
    return switch (_kind) {
      0 => power(x),
      1 => power(a * x + b),
      2 => power(a * x + b) + c,
      _ when x < d => c * x + f,
      _ => power(a * x + b) + e,
    };
  }
}
