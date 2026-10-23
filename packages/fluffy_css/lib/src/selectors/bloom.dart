/// A 64-bit ancestor Bloom filter kept as two 32-bit halves so it behaves the
/// same where integer bit operations are 32 bits wide. Every ancestor tag,
/// id and class sets two bits; a rule that needs ancestors precomputes the
/// bits it requires and a node fails the rule when any are missing.
abstract final class Bloom {
  static int _first(int atom) => ((atom * 0x9E3779B1) >> 7) & 63;

  static int _second(int atom) => ((atom * 0x85EBCA6B) >> 11) & 63;

  /// Bits of [atom] that fall in the low 32-bit half.
  static int low(int atom) => _half(_first(atom), 0) | _half(_second(atom), 0);

  /// Bits of [atom] that fall in the high 32-bit half.
  static int high(int atom) =>
      _half(_first(atom), 32) | _half(_second(atom), 32);

  static int _half(int bit, int base) {
    final shifted = bit - base;
    if (shifted < 0 || shifted > 31) return 0;
    return 1 << shifted;
  }
}
