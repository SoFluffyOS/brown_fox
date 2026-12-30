import 'dart:typed_data';

/// Reads the numbers and bits of a JBIG2 segment. Reading past the end throws
/// a [FormatException].
final class Jbig2Reader {
  Jbig2Reader(this.bytes, [this.position = 0]);

  final Uint8List bytes;
  int position;
  int _bit = 0;

  int get left => bytes.length - position;

  int byte() {
    if (position >= bytes.length) {
      throw const FormatException('JBIG2 data ends early');
    }
    return bytes[position++];
  }

  int signedByte() => byte().toSigned(8);

  int short() => (byte() << 8) | byte();

  int word() => short() * 65536 + short();

  int signedWord() => word().toSigned(32);

  int bit() {
    if (position >= bytes.length) {
      throw const FormatException('JBIG2 data ends early');
    }
    final value = (bytes[position] >> (7 - _bit)) & 1;
    _bit++;
    if (_bit == 8) {
      _bit = 0;
      position++;
    }
    return value;
  }

  int bits(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = value * 2 + bit();
    }
    return value;
  }

  /// Goes to the start of the next byte, unless at the start of one.
  void align() {
    if (_bit == 0) return;
    _bit = 0;
    position++;
  }

  /// The next [length] bytes.
  Uint8List take(int length) {
    if (length < 0 || length > left) {
      throw const FormatException('JBIG2 data ends early');
    }
    final part = Uint8List.sublistView(bytes, position, position + length);
    position += length;
    return part;
  }
}
