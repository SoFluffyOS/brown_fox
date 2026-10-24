/// A non-negative decimal as its significant digits and the position of the
/// decimal point, so rounding works on what a person reads (`1.005`) and not
/// on the binary value behind it.
///
/// The value is `0.digits × 10^exponent`. Zero has no digits.
final class Decimal {
  const Decimal(this.digits, this.exponent);

  static const zero = Decimal('', 0);

  final String digits;
  final int exponent;

  bool get isZero => digits.isEmpty;

  /// The shortest digits that read back as [value], which must be finite.
  factory Decimal.fromDouble(double value) {
    final text = value.abs().toString();
    final split = text.indexOf('e');
    final mantissa = switch (split < 0) {
      true => text,
      false => text.substring(0, split),
    };
    final power = switch (split < 0) {
      true => 0,
      false => int.parse(text.substring(split + 1)),
    };
    final dot = mantissa.indexOf('.');
    final whole = switch (dot < 0) {
      true => mantissa,
      false => mantissa.substring(0, dot),
    };
    final fraction = switch (dot < 0) {
      true => '',
      false => mantissa.substring(dot + 1),
    };
    return Decimal._normalized('$whole$fraction', whole.length + power);
  }

  factory Decimal.fromBigInt(BigInt value) {
    final text = value.abs().toString();
    return Decimal._normalized(text, text.length);
  }

  factory Decimal._normalized(String digits, int exponent) {
    var start = 0;
    while (start < digits.length && digits.codeUnitAt(start) == 0x30) {
      start++;
    }
    var end = digits.length;
    while (end > start && digits.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    if (start == end) return zero;
    return Decimal(digits.substring(start, end), exponent - start);
  }

  /// How many digits sit left of the decimal point.
  int get integerLength => switch (exponent > 0) {
    true => exponent,
    false => 0,
  };

  String get integerPart {
    if (exponent <= 0) return '0';
    if (digits.length >= exponent) return digits.substring(0, exponent);
    return digits.padRight(exponent, '0');
  }

  String get fractionPart {
    if (digits.length <= exponent) return '';
    if (exponent >= 0) return digits.substring(exponent);
    return '${'0' * -exponent}$digits';
  }

  /// This value times `10^places`.
  Decimal shifted(int places) => switch (isZero) {
    true => this,
    false => Decimal(digits, exponent + places),
  };

  /// Rounded half away from zero to [places] digits after the point.
  Decimal roundedToFraction(int places) => _keep(exponent + places);

  /// Rounded half away from zero to [count] significant digits.
  Decimal roundedToSignificant(int count) => _keep(count);

  Decimal _keep(int keep) {
    if (isZero || keep >= digits.length) return this;
    if (keep < 0) return zero;
    final up = digits.codeUnitAt(keep) >= 0x35;
    if (keep == 0) {
      return switch (up) {
        true => Decimal('1', exponent + 1),
        false => zero,
      };
    }
    final prefix = digits.substring(0, keep);
    if (!up) return Decimal._normalized(prefix, exponent);
    final bumped = (BigInt.parse(prefix) + BigInt.one).toString();
    final carried = bumped.length - prefix.length;
    return Decimal._normalized(bumped, exponent + carried);
  }

  @override
  String toString() => '0.${digits}e$exponent';
}
