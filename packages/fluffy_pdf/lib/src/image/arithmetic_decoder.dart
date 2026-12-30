import 'dart:typed_data';

// The probability of the less likely bit in each state, the states after it
// and after the likely one, and whether the two trade places. ITU-T T.88,
// table E.1.
final Uint16List _odds = Uint16List.fromList(const [
  0x5601, 0x3401, 0x1801, 0x0AC1, 0x0521, 0x0221, 0x5601, 0x5401, //
  0x4801, 0x3801, 0x3001, 0x2401, 0x1C01, 0x1601, 0x5601, 0x5401,
  0x5101, 0x4801, 0x3801, 0x3401, 0x3001, 0x2801, 0x2401, 0x2201,
  0x1C01, 0x1801, 0x1601, 0x1401, 0x1201, 0x1101, 0x0AC1, 0x09C1,
  0x08A1, 0x0521, 0x0441, 0x02A1, 0x0221, 0x0141, 0x0111, 0x0085,
  0x0049, 0x0025, 0x0015, 0x0009, 0x0005, 0x0001, 0x5601,
]);
final Uint8List _afterLikely = Uint8List.fromList(const [
  1, 2, 3, 4, 5, 38, 7, 8, 9, 10, 11, 12, 13, 29, 15, 16, 17, 18, 19, 20, //
  21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39,
  40, 41, 42, 43, 44, 45, 45, 46,
]);
final Uint8List _afterUnlikely = Uint8List.fromList(const [
  1, 6, 9, 12, 29, 33, 6, 14, 14, 14, 17, 18, 20, 21, 14, 14, 15, 16, 17, //
  18, 19, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
  36, 37, 38, 39, 40, 41, 42, 43, 46,
]);

/// The adaptive decoder of single bits that JBIG2 and JPEG 2000 share.
///
/// A context is one byte: twice its state, plus the bit it finds likely.
final class ArithmeticDecoder {
  ArithmeticDecoder(this._bytes, this._at, this._end) {
    _code = _byte(_at) << 16;
    _feed();
    _code <<= 7;
    _left -= 7;
  }

  final Uint8List _bytes;
  final int _end;
  int _at;
  int _code = 0;
  int _left = 0;
  int _range = 0x8000;

  int _byte(int at) {
    if (at >= _end) return 0xFF;
    return _bytes[at];
  }

  void _feed() {
    final next = _byte(_at + 1);
    if (_byte(_at) != 0xFF) {
      _at++;
      _code += next << 8;
      _left = 8;
      return;
    }
    if (next > 0x8F) {
      _code += 0xFF00;
      _left = 8;
      return;
    }
    _at++;
    _code += next << 9;
    _left = 7;
  }

  @pragma('vm:prefer-inline')
  int bit(Uint8List contexts, int index) {
    final context = contexts[index];
    final odds = _odds[context >> 1];
    final range = _range - odds;
    if ((_code >> 16) >= odds) {
      _code -= odds << 16;
      if (range & 0x8000 != 0) {
        _range = range;
        return context & 1;
      }
      return _settle(contexts, index, range, isUnlikely: range < odds);
    }
    final isUnlikely = range >= odds;
    return _settle(contexts, index, odds, isUnlikely: isUnlikely);
  }

  int _settle(
    Uint8List contexts,
    int index,
    int range, {
    required bool isUnlikely,
  }) {
    final context = contexts[index];
    final state = context >> 1;
    final likely = context & 1;
    var result = likely;
    if (isUnlikely) {
      result = 1 - likely;
      final trades = state == 0 || state == 6 || state == 14;
      final next = switch (trades) {
        true => result,
        false => likely,
      };
      contexts[index] = (_afterUnlikely[state] << 1) | next;
    } else {
      contexts[index] = (_afterLikely[state] << 1) | likely;
    }
    var wide = range;
    do {
      if (_left == 0) _feed();
      wide <<= 1;
      _code <<= 1;
      _left--;
    } while (wide & 0x8000 == 0);
    _range = wide;
    return result;
  }
}
