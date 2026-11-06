import 'dart:typed_data';

import 'package:fluffy_render/src/text/system_fonts/font_buffers.dart';
import 'package:fluffy_render/src/text/system_fonts/font_file.dart';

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
    return read(BytesFontFile(bytes), index);
  }

  /// The font file of face [index] of [file], read table by table: a face
  /// of a CJK collection is some 17 MB of a 20 MB file, so the file is
  /// never held whole beside it. A plain font file is read whole; `null`
  /// when the file has no such face or is damaged. The face is read
  /// straight into a buffer of [buffers] when they give one.
  static Uint8List? read(FontFile file, int index, {FontBuffers? buffers}) {
    final length = file.length;
    if (length < 12) return null;
    final header = Uint8List(12);
    if (!file.readInto(0, header, 0, 12)) return null;
    if (!isCollection(header)) {
      return _filled(length, buffers, (whole) {
        return file.readInto(0, whole, 0, length);
      });
    }
    final count = ByteData.sublistView(header).getUint32(8);
    if (index < 0 || index >= count || 12 + 4 * count > length) return null;
    final offsets = Uint8List(4);
    if (!file.readInto(12 + 4 * index, offsets, 0, 4)) return null;
    final start = ByteData.sublistView(offsets).getUint32(0);
    if (start + 12 > length) return null;
    final offsetTable = Uint8List(12);
    if (!file.readInto(start, offsetTable, 0, 12)) return null;
    final tables = ByteData.sublistView(offsetTable).getUint16(4);
    final directorySize = 12 + 16 * tables;
    if (start + directorySize > length) return null;
    final directory = Uint8List(directorySize);
    if (!file.readInto(start, directory, 0, directorySize)) return null;
    final records = ByteData.sublistView(directory);
    var size = directorySize;
    for (var table = 0; table < tables; table++) {
      final record = 12 + 16 * table;
      final offset = records.getUint32(record + 8);
      final tableLength = records.getUint32(record + 12);
      if (offset + tableLength > length) return null;
      size += (tableLength + 3) & ~3;
    }
    return _filled(size, buffers, (out) {
      final view = ByteData.sublistView(out);
      out.setRange(0, directorySize, directory);
      var at = directorySize;
      for (var table = 0; table < tables; table++) {
        final record = 12 + 16 * table;
        final offset = records.getUint32(record + 8);
        final tableLength = records.getUint32(record + 12);
        view.setUint32(record + 8, at);
        // Tables are padded to four bytes; the padding is zero.
        out.fillRange(at + tableLength, at + ((tableLength + 3) & ~3), 0);
        if (!file.readInto(offset, out, at, at + tableLength)) return false;
        at += (tableLength + 3) & ~3;
      }
      return true;
    });
  }

  /// A buffer of [length] bytes, from [buffers] when they give one, that
  /// [fill] filled; `null`, the buffer handed back, when it could not.
  static Uint8List? _filled(
    int length,
    FontBuffers? buffers,
    bool Function(Uint8List buffer) fill,
  ) {
    final buffer = buffers?.allocate(length);
    if (buffer == null) {
      final heap = Uint8List(length);
      if (!fill(heap)) return null;
      return heap;
    }
    if (fill(buffer)) return buffer;
    buffers?.release(buffer);
    return null;
  }
}
