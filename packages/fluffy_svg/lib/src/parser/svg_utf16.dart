import 'dart:typed_data';

/// The text of [bytes] after a UTF-16 byte order mark, or `null` when they
/// start with none.
String? decodeUtf16Bytes(Uint8List bytes) {
  if (bytes.length < 2) return null;
  final little = bytes[0] == 0xFF && bytes[1] == 0xFE;
  final big = bytes[0] == 0xFE && bytes[1] == 0xFF;
  if (!little && !big) return null;
  final units = Uint16List((bytes.length - 2) ~/ 2);
  for (var index = 0; index < units.length; index++) {
    final first = bytes[2 + index * 2];
    final second = bytes[3 + index * 2];
    units[index] = switch (little) {
      true => first | second << 8,
      false => first << 8 | second,
    };
  }
  return String.fromCharCodes(units);
}
