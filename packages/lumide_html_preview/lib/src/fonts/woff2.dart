import 'dart:typed_data';

import 'package:lumide_html_preview/src/fonts/brotli_decoder.dart';

/// Turns a WOFF2 font into the plain TrueType or OpenType bytes Flutter can
/// load, or returns `null` when [data] is not a font this can read.
///
/// WOFF2 compresses its tables with Brotli and stores `glyf`, `loca` and
/// `hmtx` in a smaller form that is rebuilt here (W3C WOFF2 spec, section 5).
Uint8List? woff2ToSfnt(Uint8List data) {
  try {
    return _Woff2(data).convert();
  } on BrotliException {
    return null;
  } on _Woff2Exception {
    return null;
  } on RangeError {
    return null;
  }
}

/// Most bytes of tables a single font may unpack to; big CJK fonts stay below.
const int _largestFont = 48 << 20;

final class _Woff2Exception implements Exception {
  const _Woff2Exception(this.message);

  final String message;

  @override
  String toString() => 'WOFF2: $message';
}

/// Whether [data] starts like a WOFF2 file.
bool isWoff2(Uint8List data) =>
    data.length >= 4 &&
    data[0] == 0x77 &&
    data[1] == 0x4F &&
    data[2] == 0x46 &&
    data[3] == 0x32;

const List<String> _knownTags = [
  'cmap', 'head', 'hhea', 'hmtx', 'maxp', 'name', 'OS/2', 'post', 'cvt ', //
  'fpgm', 'glyf', 'loca', 'prep', 'CFF ', 'VORG', 'EBDT', 'EBLC', 'gasp', //
  'hdmx', 'kern', 'LTSH', 'PCLT', 'VDMX', 'vhea', 'vmtx', 'BASE', 'GDEF', //
  'GPOS', 'GSUB', 'EBSC', 'JSTF', 'MATH', 'CBDT', 'CBLC', 'COLR', 'CPAL', //
  'SVG ', 'sbix', 'acnt', 'avar', 'bdat', 'bloc', 'bsln', 'cvar', 'fdsc', //
  'feat', 'fmtx', 'fvar', 'gvar', 'hsty', 'just', 'lcar', 'mort', 'morx', //
  'opbd', 'prop', 'trak', 'Zapf', 'Silf', 'Glat', 'Gloc', 'Feat', 'Sill', //
];

final class _Entry {
  _Entry(this.tag, this.flags, this.originalLength, this.storedLength);

  final String tag;
  final int flags;
  final int originalLength;

  /// Bytes this table takes in the decompressed stream.
  final int storedLength;

  Uint8List data = Uint8List(0);

  bool get isGlyfOrLoca => tag == 'glyf' || tag == 'loca';

  int get version => flags >> 6;

  bool get transformed => switch (isGlyfOrLoca) {
    true => version != 3,
    false => version != 0,
  };
}

/// Walks bytes front to back.
final class _Cursor {
  _Cursor(this.data, [this.position = 0]);

  final Uint8List data;
  int position;

  int u8() {
    if (position >= data.length) throw const _Woff2Exception('short data');
    return data[position++];
  }

  int u16() => (u8() << 8) | u8();

  int u32() => (u16() << 16) | u16();

  int i16() {
    final value = u16();
    return switch (value >= 0x8000) {
      true => value - 0x10000,
      false => value,
    };
  }

  int base128() {
    var result = 0;
    for (var index = 0; index < 5; index++) {
      final code = u8();
      if (index == 0 && code == 0x80) {
        throw const _Woff2Exception('leading zero in UIntBase128');
      }
      if (result & 0xFE000000 != 0) {
        throw const _Woff2Exception('UIntBase128 overflow');
      }
      result = (result << 7) | (code & 0x7F);
      if (code & 0x80 == 0) return result;
    }
    throw const _Woff2Exception('UIntBase128 too long');
  }

  int uShort255() {
    final code = u8();
    return switch (code) {
      253 => u16(),
      254 => u8() + 506,
      255 => u8() + 253,
      _ => code,
    };
  }

  Uint8List take(int count) {
    if (count < 0 || position + count > data.length) {
      throw const _Woff2Exception('short data');
    }
    final bytes = Uint8List.sublistView(data, position, position + count);
    position += count;
    return bytes;
  }
}

/// A byte sink that grows as needed.
final class _Sink {
  Uint8List _bytes = Uint8List(1024);
  int length = 0;

  void _room(int extra) {
    if (length + extra <= _bytes.length) return;
    var size = _bytes.length * 2;
    while (size < length + extra) {
      size *= 2;
    }
    _bytes = Uint8List(size)..setRange(0, length, _bytes);
  }

  void u8(int value) {
    _room(1);
    _bytes[length++] = value & 0xFF;
  }

  void u16(int value) {
    _room(2);
    _bytes[length++] = (value >> 8) & 0xFF;
    _bytes[length++] = value & 0xFF;
  }

  void bytes(Uint8List data) {
    _room(data.length);
    _bytes.setRange(length, length + data.length, data);
    length += data.length;
  }

  void padTo4() {
    while (length & 3 != 0) {
      u8(0);
    }
  }

  Uint8List take() => Uint8List.sublistView(_bytes, 0, length);
}

final class _Woff2 {
  _Woff2(this._data);

  final Uint8List _data;

  Uint8List? convert() {
    if (!isWoff2(_data)) return null;
    final header = _Cursor(_data, 4);
    final flavor = header.u32();
    header.u32(); // total length
    final tableCount = header.u16();
    header.u16(); // reserved
    header.u32(); // total sfnt size
    final compressedSize = header.u32();
    header.position = 48;
    // A collection holds several fonts; Flutter loads one.
    if (flavor == 0x74746366) return null;

    final entries = <_Entry>[];
    var stored = 0;
    for (var index = 0; index < tableCount; index++) {
      final flags = header.u8();
      final tag = switch (flags & 0x3F) {
        0x3F => String.fromCharCodes(header.take(4)),
        final known => _knownTags[known],
      };
      final original = header.base128();
      final probe = _Entry(tag, flags, original, 0);
      var length = original;
      if (probe.transformed) length = header.base128();
      entries.add(_Entry(tag, flags, original, length));
      stored += length;
    }

    if (stored > _largestFont) throw const _Woff2Exception('font too large');
    final compressed = header.take(compressedSize);
    final stream = brotliDecode(
      compressed,
      sizeHint: stored,
      maxSize: _largestFont,
    );
    if (stream.length != stored) {
      throw const _Woff2Exception('unexpected decompressed size');
    }
    var offset = 0;
    for (final entry in entries) {
      entry.data = Uint8List.sublistView(
        stream,
        offset,
        offset + entry.storedLength,
      );
      offset += entry.storedLength;
    }

    final byTag = {for (final entry in entries) entry.tag: entry};
    final glyf = byTag['glyf'];
    final loca = byTag['loca'];
    List<int>? xMins;
    if (glyf != null && glyf.transformed) {
      final rebuilt = _rebuildGlyf(glyf.data);
      glyf.data = rebuilt.glyf;
      xMins = rebuilt.xMins;
      if (loca != null) loca.data = rebuilt.loca;
      final head = byTag['head'];
      if (head != null && head.data.length >= 52) {
        // The rebuilt loca table always uses 32-bit offsets.
        final copy = Uint8List.fromList(head.data);
        copy[50] = 0;
        copy[51] = 1;
        head.data = copy;
      }
    }
    final hmtx = byTag['hmtx'];
    if (hmtx != null && hmtx.transformed) {
      final hhea = byTag['hhea'];
      final maxp = byTag['maxp'];
      if (hhea == null || maxp == null || xMins == null) {
        throw const _Woff2Exception('hmtx needs hhea, maxp and glyf');
      }
      hmtx.data = _rebuildHmtx(hmtx.data, hhea.data, maxp.data, xMins);
    }
    return _assemble(flavor, entries);
  }

  // ───────────── glyf ─────────────

  ({Uint8List glyf, Uint8List loca, List<int> xMins}) _rebuildGlyf(
    Uint8List table,
  ) {
    final head = _Cursor(table);
    head.u16(); // version
    final options = head.u16();
    final glyphCount = head.u16();
    head.u16(); // index format
    final contourSize = head.u32();
    final pointsSize = head.u32();
    final flagSize = head.u32();
    final glyphSize = head.u32();
    final compositeSize = head.u32();
    final bboxSize = head.u32();
    final instructionSize = head.u32();
    final contours = _Cursor(head.take(contourSize));
    final points = _Cursor(head.take(pointsSize));
    final flags = _Cursor(head.take(flagSize));
    final glyphs = _Cursor(head.take(glyphSize));
    final composites = _Cursor(head.take(compositeSize));
    final bboxes = _Cursor(head.take(bboxSize));
    final instructions = _Cursor(head.take(instructionSize));
    Uint8List? overlap;
    if (options & 1 != 0) overlap = head.take((glyphCount + 7) >> 3);

    final bitmapSize = ((glyphCount + 31) >> 5) << 2;
    final bboxBitmap = bboxes.take(bitmapSize);

    final glyf = _Sink();
    final loca = _Sink();
    final xMins = List<int>.filled(glyphCount, 0);
    for (var glyph = 0; glyph < glyphCount; glyph++) {
      final start = glyf.length;
      loca
        ..u16(start >> 16)
        ..u16(start);
      final contourCount = contours.i16();
      if (contourCount == 0) continue;
      final hasBox = bboxBitmap[glyph >> 3] & (0x80 >> (glyph & 7)) != 0;
      if (contourCount > 0) {
        final overlaps =
            overlap != null && overlap[glyph >> 3] & (0x80 >> (glyph & 7)) != 0;
        xMins[glyph] = _simpleGlyph(
          glyf,
          contourCount,
          points,
          flags,
          glyphs,
          instructions,
          switch (hasBox) {
            true => bboxes,
            false => null,
          },
          overlaps,
        );
      } else {
        if (!hasBox) throw const _Woff2Exception('composite without a box');
        final box = [bboxes.i16(), bboxes.i16(), bboxes.i16(), bboxes.i16()];
        xMins[glyph] = box[0];
        glyf
          ..u16(0xFFFF)
          ..u16(box[0])
          ..u16(box[1])
          ..u16(box[2])
          ..u16(box[3]);
        _composite(glyf, composites, glyphs, instructions);
      }
      glyf.padTo4();
    }
    final end = glyf.length;
    loca
      ..u16(end >> 16)
      ..u16(end);
    return (glyf: glyf.take(), loca: loca.take(), xMins: xMins);
  }

  /// Writes a simple glyph and returns its xMin.
  int _simpleGlyph(
    _Sink out,
    int contourCount,
    _Cursor points,
    _Cursor flags,
    _Cursor glyphs,
    _Cursor instructions,
    _Cursor? boxes,
    bool overlaps,
  ) {
    final ends = <int>[];
    var last = -1;
    for (var index = 0; index < contourCount; index++) {
      last += points.uShort255();
      ends.add(last);
    }
    final count = last + 1;
    final xs = List<int>.filled(count, 0);
    final ys = List<int>.filled(count, 0);
    final onCurve = List<bool>.filled(count, true);
    var x = 0;
    var y = 0;
    for (var index = 0; index < count; index++) {
      var flag = flags.u8();
      onCurve[index] = flag & 0x80 == 0;
      flag &= 0x7F;
      int dx;
      int dy;
      int signed(int flagBit, int value) => switch (flagBit & 1) {
        1 => value,
        _ => -value,
      };
      if (flag < 10) {
        dx = 0;
        dy = signed(flag, ((flag & 14) << 7) + glyphs.u8());
      } else if (flag < 20) {
        dx = signed(flag, (((flag - 10) & 14) << 7) + glyphs.u8());
        dy = 0;
      } else if (flag < 84) {
        final b0 = flag - 20;
        final b1 = glyphs.u8();
        dx = signed(flag, 1 + (b0 & 0x30) + (b1 >> 4));
        dy = signed(flag >> 1, 1 + ((b0 & 0x0C) << 2) + (b1 & 0x0F));
      } else if (flag < 120) {
        final b0 = flag - 84;
        final b1 = glyphs.u8();
        final b2 = glyphs.u8();
        dx = signed(flag, 1 + ((b0 ~/ 12) << 8) + b1);
        dy = signed(flag >> 1, 1 + (((b0 % 12) >> 2) << 8) + b2);
      } else if (flag < 124) {
        final b1 = glyphs.u8();
        final b2 = glyphs.u8();
        final b3 = glyphs.u8();
        dx = signed(flag, (b1 << 4) + (b2 >> 4));
        dy = signed(flag >> 1, ((b2 & 0x0F) << 8) + b3);
      } else {
        final b1 = glyphs.u8();
        final b2 = glyphs.u8();
        final b3 = glyphs.u8();
        final b4 = glyphs.u8();
        dx = signed(flag, (b1 << 8) + b2);
        dy = signed(flag >> 1, (b3 << 8) + b4);
      }
      x += dx;
      y += dy;
      xs[index] = x;
      ys[index] = y;
    }
    final instructionLength = glyphs.uShort255();
    final program = instructions.take(instructionLength);

    int xMin;
    int yMin;
    int xMax;
    int yMax;
    if (boxes != null) {
      xMin = boxes.i16();
      yMin = boxes.i16();
      xMax = boxes.i16();
      yMax = boxes.i16();
    } else if (count == 0) {
      xMin = yMin = xMax = yMax = 0;
    } else {
      xMin = xMax = xs[0];
      yMin = yMax = ys[0];
      for (var index = 1; index < count; index++) {
        if (xs[index] < xMin) xMin = xs[index];
        if (xs[index] > xMax) xMax = xs[index];
        if (ys[index] < yMin) yMin = ys[index];
        if (ys[index] > yMax) yMax = ys[index];
      }
    }
    out
      ..u16(contourCount)
      ..u16(xMin)
      ..u16(yMin)
      ..u16(xMax)
      ..u16(yMax);
    for (final end in ends) {
      out.u16(end);
    }
    out
      ..u16(instructionLength)
      ..bytes(program);

    // Flags with repeats, then the x and y deltas.
    final flagBytes = <int>[];
    final xBytes = _Sink();
    final yBytes = _Sink();
    var previousX = 0;
    var previousY = 0;
    for (var index = 0; index < count; index++) {
      var flag = switch (onCurve[index]) {
        true => 1,
        false => 0,
      };
      if (index == 0 && overlaps) flag |= 0x40;
      final dx = xs[index] - previousX;
      final dy = ys[index] - previousY;
      previousX = xs[index];
      previousY = ys[index];
      if (dx == 0) {
        flag |= 0x10;
      } else if (dx.abs() <= 255) {
        flag |= 0x02;
        if (dx > 0) flag |= 0x10;
        xBytes.u8(dx.abs());
      } else {
        xBytes.u16(dx);
      }
      if (dy == 0) {
        flag |= 0x20;
      } else if (dy.abs() <= 255) {
        flag |= 0x04;
        if (dy > 0) flag |= 0x20;
        yBytes.u8(dy.abs());
      } else {
        yBytes.u16(dy);
      }
      flagBytes.add(flag);
    }
    var index = 0;
    while (index < flagBytes.length) {
      final flag = flagBytes[index];
      var run = 1;
      while (index + run < flagBytes.length &&
          flagBytes[index + run] == flag &&
          run < 256) {
        run++;
      }
      if (run > 1) {
        out
          ..u8(flag | 0x08)
          ..u8(run - 1);
      } else {
        out.u8(flag);
      }
      index += run;
    }
    out
      ..bytes(xBytes.take())
      ..bytes(yBytes.take());
    return xMin;
  }

  void _composite(
    _Sink out,
    _Cursor composites,
    _Cursor glyphs,
    _Cursor instructions,
  ) {
    var more = true;
    var hasInstructions = false;
    while (more) {
      final flags = composites.u16();
      final glyphIndex = composites.u16();
      out
        ..u16(flags)
        ..u16(glyphIndex);
      var argumentBytes = switch (flags & 0x0001) {
        0 => 2,
        _ => 4,
      };
      if (flags & 0x0008 != 0) {
        argumentBytes += 2;
      } else if (flags & 0x0040 != 0) {
        argumentBytes += 4;
      } else if (flags & 0x0080 != 0) {
        argumentBytes += 8;
      }
      out.bytes(composites.take(argumentBytes));
      more = flags & 0x0020 != 0;
      if (flags & 0x0100 != 0) hasInstructions = true;
    }
    if (hasInstructions) {
      final length = glyphs.uShort255();
      out
        ..u16(length)
        ..bytes(instructions.take(length));
    }
  }

  // ───────────── hmtx ─────────────

  Uint8List _rebuildHmtx(
    Uint8List table,
    Uint8List hhea,
    Uint8List maxp,
    List<int> xMins,
  ) {
    final cursor = _Cursor(table);
    final flags = cursor.u8();
    if (flags & 0xFC != 0) throw const _Woff2Exception('reserved hmtx flags');
    final hasLsb = flags & 1 == 0;
    final hasBearings = flags & 2 == 0;
    if (hasLsb && hasBearings) throw const _Woff2Exception('bad hmtx flags');
    final glyphCount = (maxp[4] << 8) | maxp[5];
    var metricCount = (hhea[34] << 8) | hhea[35];
    if (metricCount > glyphCount) metricCount = glyphCount;
    final advances = [for (var i = 0; i < metricCount; i++) cursor.u16()];
    final lsb = switch (hasLsb) {
      true => [for (var i = 0; i < metricCount; i++) cursor.i16()],
      false => [for (var i = 0; i < metricCount; i++) xMins[i]],
    };
    final extra = glyphCount - metricCount;
    final bearings = switch (hasBearings) {
      true => [for (var i = 0; i < extra; i++) cursor.i16()],
      false => [for (var i = 0; i < extra; i++) xMins[metricCount + i]],
    };
    final out = _Sink();
    for (var index = 0; index < metricCount; index++) {
      out
        ..u16(advances[index])
        ..u16(lsb[index]);
    }
    for (final bearing in bearings) {
      out.u16(bearing);
    }
    return out.take();
  }

  // ───────────── sfnt ─────────────

  Uint8List _assemble(int flavor, List<_Entry> entries) {
    final sorted = [...entries]..sort((a, b) => a.tag.compareTo(b.tag));
    final count = sorted.length;
    var entrySelector = 0;
    while (1 << (entrySelector + 1) <= count) {
      entrySelector++;
    }
    final searchRange = (1 << entrySelector) * 16;
    final out = _Sink()
      ..u16(flavor >> 16)
      ..u16(flavor)
      ..u16(count)
      ..u16(searchRange)
      ..u16(entrySelector)
      ..u16(count * 16 - searchRange);
    var offset = 12 + 16 * count;
    final offsets = <int>[];
    for (final entry in sorted) {
      offsets.add(offset);
      offset += (entry.data.length + 3) & ~3;
    }
    // head.checkSumAdjustment is zero while the other checksums are made.
    for (final entry in sorted) {
      if (entry.tag == 'head' && entry.data.length >= 12) {
        final copy = Uint8List.fromList(entry.data);
        copy.fillRange(8, 12, 0);
        entry.data = copy;
      }
    }
    var fileSum = 0;
    final header = out.take();
    fileSum += _checksum(header, 0, header.length);
    final directory = _Sink();
    for (var index = 0; index < count; index++) {
      final entry = sorted[index];
      final sum = _checksum(entry.data, 0, entry.data.length);
      fileSum = (fileSum + sum) & 0xFFFFFFFF;
      for (final unit in entry.tag.codeUnits) {
        directory.u8(unit);
      }
      directory
        ..u16(sum >> 16)
        ..u16(sum)
        ..u16(offsets[index] >> 16)
        ..u16(offsets[index])
        ..u16(entry.data.length >> 16)
        ..u16(entry.data.length);
    }
    final directoryBytes = directory.take();
    fileSum =
        (fileSum + _checksum(directoryBytes, 0, directoryBytes.length)) &
        0xFFFFFFFF;
    final adjustment = (0xB1B0AFBA - fileSum) & 0xFFFFFFFF;

    final result = _Sink()
      ..bytes(header)
      ..bytes(directoryBytes);
    for (final entry in sorted) {
      var data = entry.data;
      if (entry.tag == 'head' && data.length >= 12) {
        data = Uint8List.fromList(data);
        data[8] = (adjustment >> 24) & 0xFF;
        data[9] = (adjustment >> 16) & 0xFF;
        data[10] = (adjustment >> 8) & 0xFF;
        data[11] = adjustment & 0xFF;
      }
      result
        ..bytes(data)
        ..padTo4();
    }
    return result.take();
  }

  static int _checksum(Uint8List data, int start, int end) {
    var sum = 0;
    var index = start;
    while (index + 4 <= end) {
      sum +=
          (data[index] << 24) |
          (data[index + 1] << 16) |
          (data[index + 2] << 8) |
          data[index + 3];
      index += 4;
    }
    var shift = 24;
    while (index < end) {
      sum += data[index] << shift;
      shift -= 8;
      index++;
    }
    return sum & 0xFFFFFFFF;
  }
}
