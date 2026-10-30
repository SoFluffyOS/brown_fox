import 'dart:typed_data';

/// Takes one face out of a TrueType or OpenType collection (`.ttc`), as a
/// font file of its own: the text engine loads only the first face of a
/// collection it is given.
abstract final class SfntCollection {
  /// Whether [bytes] are a font collection.
  static bool isCollection(Uint8List bytes) =>
      bytes.length >= 12 &&
      bytes[0] == 0x74 &&
      bytes[1] == 0x74 &&
      bytes[2] == 0x63 &&
      bytes[3] == 0x66;

  /// The font file of face [index] of the collection [bytes], [bytes]
  /// themselves when they are a plain font file, or `null` when the
  /// collection has no such face or is damaged.
  static Uint8List? face(Uint8List bytes, int index) {
    if (!isCollection(bytes)) return bytes;
    final data = ByteData.sublistView(bytes);
    final count = data.getUint32(8);
    if (index < 0 || index >= count || 12 + 4 * count > bytes.length) {
      return null;
    }
    final start = data.getUint32(12 + 4 * index);
    if (start + 12 > bytes.length) return null;
    final tables = data.getUint16(start + 4);
    final directoryEnd = start + 12 + 16 * tables;
    if (directoryEnd > bytes.length) return null;
    var size = 12 + 16 * tables;
    for (var table = 0; table < tables; table++) {
      final record = start + 12 + 16 * table;
      final offset = data.getUint32(record + 8);
      final length = data.getUint32(record + 12);
      if (offset + length > bytes.length) return null;
      size += (length + 3) & ~3;
    }
    final out = Uint8List(size);
    final view = ByteData.sublistView(out);
    out.setRange(0, 12, bytes, start);
    var at = 12 + 16 * tables;
    for (var table = 0; table < tables; table++) {
      final record = start + 12 + 16 * table;
      final offset = data.getUint32(record + 8);
      final length = data.getUint32(record + 12);
      final target = 12 + 16 * table;
      out.setRange(target, target + 16, bytes, record);
      view.setUint32(target + 8, at);
      out.setRange(at, at + length, bytes, offset);
      at += (length + 3) & ~3;
    }
    return out;
  }
}
