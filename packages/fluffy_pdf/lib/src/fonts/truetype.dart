import 'dart:typed_data';

import 'package:fluffy_pdf/src/fonts/cff.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// Maps character codes to glyphs, as one subtable of `cmap` does.
typedef CmapTable = ({int platform, int encoding, int offset});

/// A TrueType font, or an OpenType font whose outlines are CFF.
final class TrueTypeFont implements FontProgram {
  TrueTypeFont._(this._data, this._tables) {
    final head = _tables['head'];
    if (head != null && head.$2 >= 54) {
      final units = _u16(head.$1 + 18);
      if (units >= 16) _unitsPerEm = units;
      _isLongLoca = _u16(head.$1 + 50) != 0;
    }
    if (_tables['maxp'] case (final offset, final length)? when length >= 6) {
      _declaredGlyphs = _u16(offset + 4);
    }
    if (_tables['hhea'] case (final offset, final length)? when length >= 36) {
      _metricCount = _u16(offset + 34);
    }
    if (_tables['CFF '] case (final offset, final length)?) {
      _cff = CffFont.parse(
        Uint8List.sublistView(_data, offset, offset + length),
      );
    }
    _readCmaps();
  }

  /// Reads [bytes], or returns null if they are no font.
  static TrueTypeFont? parse(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    var start = 0;
    if (data.getUint32(0) == 0x74746366) start = data.getUint32(12);
    if (start + 12 > bytes.length) return null;
    final count = data.getUint16(start + 4);
    final tables = <String, (int, int)>{};
    for (var i = 0; i < count; i++) {
      final at = start + 12 + i * 16;
      if (at + 16 > bytes.length) break;
      final tag = String.fromCharCodes(bytes, at, at + 4);
      final offset = data.getUint32(at + 8);
      if (offset >= bytes.length) continue;
      final length = data.getUint32(at + 12).clamp(0, bytes.length - offset);
      tables[tag] = (offset, length);
    }
    if (!tables.containsKey('glyf') && !tables.containsKey('CFF ')) return null;
    try {
      return TrueTypeFont._(data, tables);
    } on RangeError {
      return null;
    }
  }

  final ByteData _data;
  final Map<String, (int, int)> _tables;
  int _unitsPerEm = 1000;
  bool _isLongLoca = false;
  int _declaredGlyphs = 0;
  int _metricCount = 0;
  CffFont? _cff;

  /// The CFF outlines, if that is what the font has.
  CffFont? get cff => _cff;

  /// The subtables of `cmap`.
  final List<CmapTable> cmaps = [];

  int _u16(int at) => switch (at + 2 <= _data.lengthInBytes && at >= 0) {
    true => _data.getUint16(at),
    false => 0,
  };

  int _i16(int at) => switch (at + 2 <= _data.lengthInBytes && at >= 0) {
    true => _data.getInt16(at),
    false => 0,
  };

  int _u32(int at) => switch (at + 4 <= _data.lengthInBytes && at >= 0) {
    true => _data.getUint32(at),
    false => 0,
  };

  @override
  int get glyphCount {
    if (_cff case final cff?) return cff.glyphCount;
    if (_declaredGlyphs > 0) return _declaredGlyphs;
    final size = _tables['loca']?.$2 ?? 0;
    return switch (_isLongLoca) {
      true => size ~/ 4 - 1,
      false => size ~/ 2 - 1,
    };
  }

  void _readCmaps() {
    final table = _tables['cmap'];
    if (table == null) return;
    final (offset, length) = table;
    final count = _u16(offset + 2);
    for (var i = 0; i < count && 4 + i * 8 + 8 <= length; i++) {
      final at = offset + 4 + i * 8;
      // No other platforms exist: the font is damaged.
      if (_u16(at) > 4) throw RangeError('cmap');
      cmaps.add((
        platform: _u16(at),
        encoding: _u16(at + 2),
        offset: offset + _u32(at + 4),
      ));
    }
  }

  /// The subtable for [platform] and [encoding], or null.
  CmapTable? cmap(int platform, int encoding) {
    for (final table in cmaps) {
      if (table.platform == platform && table.encoding == encoding) {
        return table;
      }
    }
    return null;
  }

  /// The best subtable for Unicode, or null.
  late final CmapTable? unicodeCmap =
      cmap(3, 10) ??
      cmap(3, 1) ??
      cmap(0, 4) ??
      cmap(0, 3) ??
      cmap(0, 1) ??
      cmap(0, 0) ??
      cmap(0, 2);

  /// The glyph that [table] has for [code], or 0.
  int lookup(CmapTable table, int code) {
    final at = table.offset;
    switch (_u16(at)) {
      case 0:
        if (code > 255 || at + 6 + code >= _data.lengthInBytes) return 0;
        return _data.getUint8(at + 6 + code);
      case 4:
        if (code > 0xFFFF) return 0;
        final segments = _u16(at + 6) ~/ 2;
        final ends = at + 14;
        var low = 0;
        var high = segments;
        while (low < high) {
          final middle = (low + high) >> 1;
          if (_u16(ends + middle * 2) < code) {
            low = middle + 1;
          } else {
            high = middle;
          }
        }
        if (low >= segments) return 0;
        final starts = ends + segments * 2 + 2;
        final start = _u16(starts + low * 2);
        if (code < start) return 0;
        final delta = _u16(starts + segments * 2 + low * 2);
        final rangeAt = starts + segments * 4 + low * 2;
        final range = _u16(rangeAt);
        if (range == 0) return (code + delta) & 0xFFFF;
        final glyph = _u16(rangeAt + range + (code - start) * 2);
        if (glyph == 0) return 0;
        return (glyph + delta) & 0xFFFF;
      case 6:
        final first = _u16(at + 6);
        final count = _u16(at + 8);
        if (code < first || code >= first + count) return 0;
        return _u16(at + 10 + (code - first) * 2);
      case 12:
        final groups = _u32(at + 12);
        var low = 0;
        var high = groups;
        while (low < high) {
          final middle = (low + high) >> 1;
          if (_u32(at + 16 + middle * 12 + 4) < code) {
            low = middle + 1;
          } else {
            high = middle;
          }
        }
        if (low >= groups) return 0;
        final group = at + 16 + low * 12;
        final start = _u32(group);
        if (code < start) return 0;
        return _u32(group + 8) + code - start;
    }
    return 0;
  }

  late final Map<String, int> _names = _readNames();

  Map<String, int> _readNames() {
    final names = <String, int>{};
    final table = _tables['post'];
    if (table == null) return names;
    final (offset, length) = table;
    final version = _u32(offset);
    if (version == 0x00010000) {
      for (final (glyph, name) in macGlyphNames.indexed) {
        names[name] = glyph;
      }
    }
    if (version != 0x00020000) return names;
    final count = _u16(offset + 32);
    final own = <String>[];
    var at = offset + 34 + count * 2;
    final end = offset + length;
    while (at < end) {
      final size = _data.getUint8(at);
      if (at + 1 + size > end) break;
      own.add(
        String.fromCharCodes([
          for (var i = 0; i < size; i++) _data.getUint8(at + 1 + i),
        ]),
      );
      at += 1 + size;
    }
    for (var glyph = 0; glyph < count; glyph++) {
      final index = _u16(offset + 34 + glyph * 2);
      if (index < 258) {
        names.putIfAbsent(macGlyphNames[index], () => glyph);
      } else if (index - 258 < own.length) {
        names.putIfAbsent(own[index - 258], () => glyph);
      }
    }
    return names;
  }

  @override
  int glyphNamed(String name) => _cff?.glyphNamed(name) ?? _names[name] ?? 0;

  @override
  double? advance(int glyph) {
    final table = _tables['hmtx'];
    if (table == null || _metricCount == 0) return _cff?.advance(glyph);
    final index = glyph.clamp(0, _metricCount - 1);
    if (index * 4 + 2 > table.$2) return null;
    return _u16(table.$1 + index * 4) * 1000 / _unitsPerEm;
  }

  @override
  void outline(int glyph, PathBuffer path) {
    if (_cff case final cff?) return cff.outline(glyph, path);
    final scale = 1 / _unitsPerEm;
    _glyph(glyph, path, scale, 0, 0, scale, 0, 0, 0);
  }

  (int, int) _place(int glyph) {
    final loca = _tables['loca'];
    final glyf = _tables['glyf'];
    if (loca == null || glyf == null || glyph < 0) return (0, 0);
    final int from;
    final int to;
    if (_isLongLoca) {
      if ((glyph + 2) * 4 > loca.$2) return (0, 0);
      from = _u32(loca.$1 + glyph * 4);
      to = _u32(loca.$1 + glyph * 4 + 4);
    } else {
      if ((glyph + 2) * 2 > loca.$2) return (0, 0);
      from = _u16(loca.$1 + glyph * 2) * 2;
      to = _u16(loca.$1 + glyph * 2 + 2) * 2;
    }
    if (to == from || from >= glyf.$2) return (0, 0);
    // Glyphs need not be in order.
    final end = switch (to < from) {
      true => glyf.$2,
      false => to.clamp(0, glyf.$2),
    };
    return (glyf.$1 + from, glyf.$1 + end);
  }

  void _glyph(
    int glyph,
    PathBuffer path,
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
    int depth,
  ) {
    final (start, end) = _place(glyph);
    if (end - start < 10 || depth > 8) return;
    final contours = _i16(start);
    if (contours < 0) {
      return _composite(start + 10, end, path, a, b, c, d, e, f, depth);
    }
    if (contours == 0) return;
    final pointCount = _u16(start + 10 + contours * 2 - 2) + 1;
    var at = start + 10 + contours * 2;
    at += 2 + _u16(at);
    final flags = Uint8List(pointCount);
    for (var i = 0; i < pointCount;) {
      if (at >= end) return;
      final flag = _data.getUint8(at++);
      flags[i++] = flag;
      if (flag & 8 == 0) continue;
      if (at >= end) return;
      for (var n = _data.getUint8(at++); n > 0 && i < pointCount; n--) {
        flags[i++] = flag;
      }
    }
    final xs = Float64List(pointCount);
    final ys = Float64List(pointCount);
    var value = 0;
    for (var i = 0; i < pointCount; i++) {
      final flag = flags[i];
      if (flag & 2 != 0) {
        if (at >= end) return;
        final delta = _data.getUint8(at++);
        value += switch (flag & 16) {
          0 => -delta,
          _ => delta,
        };
      } else if (flag & 16 == 0) {
        value += _i16(at);
        at += 2;
      }
      xs[i] = value.toDouble();
    }
    value = 0;
    for (var i = 0; i < pointCount; i++) {
      final flag = flags[i];
      if (flag & 4 != 0) {
        if (at >= end) return;
        final delta = _data.getUint8(at++);
        value += switch (flag & 32) {
          0 => -delta,
          _ => delta,
        };
      } else if (flag & 32 == 0) {
        value += _i16(at);
        at += 2;
      }
      ys[i] = value.toDouble();
    }
    for (var i = 0; i < pointCount; i++) {
      final x = xs[i];
      final y = ys[i];
      xs[i] = a * x + c * y + e;
      ys[i] = b * x + d * y + f;
    }
    var first = 0;
    for (var n = 0; n < contours; n++) {
      final last = _u16(start + 10 + n * 2);
      if (last >= pointCount) return;
      if (last > first) _contour(path, flags, xs, ys, first, last);
      first = last + 1;
    }
  }

  static void _contour(
    PathBuffer path,
    Uint8List flags,
    Float64List xs,
    Float64List ys,
    int first,
    int last,
  ) {
    final count = last - first + 1;
    // Start on a point of the curve, or between two control points.
    var offset = 0;
    while (offset < count && flags[first + offset] & 1 == 0) {
      offset++;
    }
    final double startX;
    final double startY;
    if (offset == count) {
      offset = 0;
      startX = (xs[first] + xs[last]) / 2;
      startY = (ys[first] + ys[last]) / 2;
    } else {
      startX = xs[first + offset];
      startY = ys[first + offset];
      offset++;
    }
    path.moveTo(startX, startY);
    var hasControl = false;
    var controlX = 0.0;
    var controlY = 0.0;
    final steps = switch (offset) {
      0 => count,
      _ => count - 1,
    };
    for (var n = 0; n < steps; n++) {
      final i = first + (offset + n) % count;
      final x = xs[i];
      final y = ys[i];
      if (flags[i] & 1 != 0) {
        if (hasControl) {
          path.quadTo(controlX, controlY, x, y);
        } else {
          path.lineTo(x, y);
        }
        hasControl = false;
        continue;
      }
      if (hasControl) {
        path.quadTo(controlX, controlY, (controlX + x) / 2, (controlY + y) / 2);
      }
      hasControl = true;
      controlX = x;
      controlY = y;
    }
    if (hasControl) path.quadTo(controlX, controlY, startX, startY);
    path.close();
  }

  void _composite(
    int start,
    int end,
    PathBuffer path,
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
    int depth,
  ) {
    var at = start;
    double fixed() {
      final value = _i16(at) / 16384;
      at += 2;
      return value;
    }

    while (at + 4 <= end) {
      final flags = _u16(at);
      final glyph = _u16(at + 2);
      at += 4;
      var dx = 0.0;
      var dy = 0.0;
      if (flags & 1 != 0) {
        dx = _i16(at).toDouble();
        dy = _i16(at + 2).toDouble();
        at += 4;
      } else {
        dx = _data.getInt8(at).toDouble();
        dy = _data.getInt8(at + 1).toDouble();
        at += 2;
      }
      // Offsets by matching points are too rare to follow.
      if (flags & 2 == 0) dx = dy = 0;
      var xx = 1.0;
      var xy = 0.0;
      var yx = 0.0;
      var yy = 1.0;
      if (flags & 8 != 0) {
        xx = yy = fixed();
      } else if (flags & 0x40 != 0) {
        xx = fixed();
        yy = fixed();
      } else if (flags & 0x80 != 0) {
        xx = fixed();
        xy = fixed();
        yx = fixed();
        yy = fixed();
      }
      _glyph(
        glyph,
        path,
        a * xx + c * xy,
        b * xx + d * xy,
        a * yx + c * yy,
        b * yx + d * yy,
        a * dx + c * dy + e,
        b * dx + d * dy + f,
        depth + 1,
      );
      if (flags & 0x20 == 0) return;
    }
  }
}
