import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/inflate.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';

/// Decodes `/ASCIIHexDecode` data.
Uint8List decodeAsciiHex(Uint8List input) {
  final out = BytesBuilder(copy: false);
  var high = -1;
  for (final byte in input) {
    if (byte == 0x3E) break;
    final digit = hexDigit(byte);
    if (digit < 0) continue;
    if (high < 0) {
      high = digit;
      continue;
    }
    out.addByte((high << 4) | digit);
    high = -1;
  }
  if (high >= 0) out.addByte(high << 4);
  return out.takeBytes();
}

/// Decodes `/ASCII85Decode` data.
Uint8List decodeAscii85(Uint8List input) {
  final out = BytesBuilder(copy: false);
  final group = Uint8List(5);
  var count = 0;

  void flush(int digits) {
    for (var i = digits; i < 5; i++) {
      group[i] = 84;
    }
    var value = 0;
    for (var i = 0; i < 5; i++) {
      value = value * 85 + group[i];
    }
    for (var i = 0; i < digits - 1; i++) {
      out.addByte((value ~/ const [16777216, 65536, 256, 1][i]) & 255);
    }
  }

  var at = 0;
  if (input.length > 1 && input[0] == 0x3C && input[1] == 0x7E) at = 2;
  for (; at < input.length; at++) {
    final byte = input[at];
    if (byte == 0x7E) break;
    if (byte == 0x7A && count == 0) {
      out.add(const [0, 0, 0, 0]);
      continue;
    }
    if (byte < 0x21 || byte > 0x75) continue;
    group[count++] = byte - 0x21;
    if (count == 5) {
      flush(5);
      count = 0;
    }
  }
  if (count > 1) flush(count);
  return out.takeBytes();
}

/// Decodes `/RunLengthDecode` data.
Uint8List decodeRunLength(Uint8List input) {
  final out = BytesBuilder(copy: false);
  var at = 0;
  while (at < input.length) {
    final length = input[at++];
    if (length == 128) break;
    if (length < 128) {
      final end = (at + length + 1).clamp(0, input.length);
      out.add(Uint8List.sublistView(input, at, end));
      at = end;
      continue;
    }
    if (at >= input.length) break;
    out.add(Uint8List(257 - length)..fillRange(0, 257 - length, input[at++]));
  }
  return out.takeBytes();
}

/// Decodes `/LZWDecode` data. [earlyChange] is 1 when codes grow one entry
/// before they have to, which is how nearly every file is written.
Uint8List decodeLzw(Uint8List input, {int earlyChange = 1}) {
  final prefix = Uint16List(4097);
  final suffix = Uint8List(4097);
  final lengths = Uint16List(4097);
  for (var i = 0; i < 256; i++) {
    suffix[i] = i;
    lengths[i] = 1;
  }
  var out = Uint8List(input.length * 4 + 4096);
  var size = 0;
  var next = 258;
  var width = 9;
  var previous = -1;
  var buffer = 0;
  var bits = 0;
  var at = 0;
  while (true) {
    while (bits < width && at < input.length) {
      buffer = ((buffer << 8) | input[at++]) & 0xFFFFFF;
      bits += 8;
    }
    if (bits < width) break;
    final code = (buffer >> (bits - width)) & ((1 << width) - 1);
    bits -= width;
    if (code == 256) {
      next = 258;
      width = 9;
      previous = -1;
      continue;
    }
    if (code == 257) break;
    if (code > next || (code == next && previous < 0)) break;
    if (code >= 256 && code < 258) break;
    // A code that is only now being defined repeats the previous string.
    final isNew = code == next;
    final source = switch (isNew) {
      true => previous,
      false => code,
    };
    final length = lengths[source];
    if (size + length + 1 > out.length) {
      if (size > maxInflatedBytes) break;
      final grown = Uint8List(out.length * 2 + length);
      grown.setRange(0, size, out);
      out = grown;
    }
    var entry = source;
    for (var i = size + length - 1; i >= size; i--) {
      out[i] = suffix[entry];
      entry = prefix[entry];
    }
    final first = out[size];
    size += length;
    if (isNew) out[size++] = first;
    if (previous >= 0 && next < 4096) {
      prefix[next] = previous;
      suffix[next] = first;
      lengths[next] = lengths[previous] + 1;
      next++;
      final limit = next + earlyChange;
      if (limit >= 2048) {
        width = 12;
      } else if (limit >= 1024) {
        width = 11;
      } else if (limit >= 512) {
        width = 10;
      }
    }
    previous = code;
  }
  return Uint8List.sublistView(out, 0, size);
}

/// Undoes the PNG and TIFF predictors of `/FlateDecode` and `/LZWDecode`.
Uint8List undoPredictor(
  Uint8List data, {
  required int predictor,
  required int colors,
  required int bits,
  required int columns,
}) {
  if (predictor < 2) return data;
  final pixel = ((colors * bits + 7) ~/ 8).clamp(1, 1 << 16);
  final row = (columns * colors * bits + 7) ~/ 8;
  if (row <= 0) return data;
  if (predictor == 2) return _undoTiff(data, row, colors, bits, columns);

  final rows = (data.length + row) ~/ (row + 1);
  final out = Uint8List(rows * row);
  var from = 0;
  var to = 0;
  for (var y = 0; y < rows; y++) {
    if (from >= data.length) break;
    final filter = data[from++];
    final length = (data.length - from).clamp(0, row);
    final up = to - row;
    switch (filter) {
      case 1:
        for (var i = 0; i < length; i++) {
          var value = data[from + i];
          if (i >= pixel) value += out[to + i - pixel];
          out[to + i] = value;
        }
      case 2 when y > 0:
        for (var i = 0; i < length; i++) {
          out[to + i] = data[from + i] + out[up + i];
        }
      case 3:
        for (var i = 0; i < length; i++) {
          var sum = 0;
          if (i >= pixel) sum = out[to + i - pixel];
          if (y > 0) sum += out[up + i];
          out[to + i] = data[from + i] + (sum >> 1);
        }
      case 4:
        for (var i = 0; i < length; i++) {
          var a = 0;
          var b = 0;
          var c = 0;
          if (i >= pixel) a = out[to + i - pixel];
          if (y > 0) {
            b = out[up + i];
            if (i >= pixel) c = out[up + i - pixel];
          }
          final pa = (b - c).abs();
          final pb = (a - c).abs();
          final pc = (a + b - c - c).abs();
          var predicted = c;
          if (pa <= pb && pa <= pc) {
            predicted = a;
          } else if (pb <= pc) {
            predicted = b;
          }
          out[to + i] = data[from + i] + predicted;
        }
      default:
        out.setRange(to, to + length, data, from);
    }
    from += row;
    to += row;
  }
  return out;
}

Uint8List _undoTiff(
  Uint8List data,
  int row,
  int colors,
  int bits,
  int columns,
) {
  final out = Uint8List.fromList(data);
  final rows = out.length ~/ row;
  for (var y = 0; y < rows; y++) {
    final start = y * row;
    if (bits == 8) {
      for (var i = colors; i < row; i++) {
        out[start + i] += out[start + i - colors];
      }
      continue;
    }
    if (bits == 16) {
      for (var i = colors * 2; i + 1 < row; i += 2) {
        final at = start + i;
        final left = at - colors * 2;
        final sum =
            ((out[at] << 8) | out[at + 1]) + ((out[left] << 8) | out[left + 1]);
        out[at] = sum >> 8;
        out[at + 1] = sum;
      }
      continue;
    }
    final mask = (1 << bits) - 1;
    final left = List<int>.filled(colors, 0);
    for (var i = 0; i < columns * colors; i++) {
      final bit = i * bits;
      final at = start + (bit >> 3);
      final shift = 8 - bits - (bit & 7);
      final value = (((out[at] >> shift) & mask) + left[i % colors]) & mask;
      left[i % colors] = value;
      out[at] = (out[at] & ~(mask << shift)) | (value << shift);
    }
  }
  return out;
}
