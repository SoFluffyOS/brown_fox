import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/icc_curve.dart';
import 'package:fluffy_pdf/src/graphics/screen_color.dart';

/// A profile that lists the colors of a grid of mixes, as those of printers
/// do.
///
/// The colors of the grid are turned into sRGB once, so that all that is left
/// for a color is to look between its neighbours.
final class IccLookup {
  IccLookup._(this._inputs, this._sizes, this._colors);

  final List<IccCurve> _inputs;

  /// How many mixes the grid has in each direction.
  final List<int> _sizes;

  /// sRGB from 0 to 255 for each mix. The last component changes fastest.
  final Float32List _colors;

  static const int _maxMixes = 1 << 20;

  /// Reads the table at [at] of a profile with [components].
  static IccLookup? read(
    ByteData data,
    int at,
    int components, {
    required bool isLab,
  }) {
    if (at < 0 || at + 52 > data.lengthInBytes) return null;
    if (data.getUint8(at + 8) != components || data.getUint8(at + 9) != 3) {
      return null;
    }
    return switch (data.getUint32(at)) {
      0x6D667431 => _readOld(data, at, components, isLab: isLab, isWide: false),
      0x6D667432 => _readOld(data, at, components, isLab: isLab, isWide: true),
      0x6D414220 => _readNew(data, at, components, isLab: isLab),
      _ => null,
    };
  }

  static int _count(List<int> sizes) =>
      sizes.fold(1, (count, size) => count * size);

  /// `mft1` and `mft2`: tables before and after the grid.
  static IccLookup? _readOld(
    ByteData data,
    int at,
    int components, {
    required bool isLab,
    required bool isWide,
  }) {
    final sizes = List.filled(components, data.getUint8(at + 10));
    final mixes = _count(sizes);
    final (inputSize, outputSize, start) = switch (isWide) {
      true => (data.getUint16(at + 48), data.getUint16(at + 50), at + 52),
      false => (256, 256, at + 48),
    };
    final (width, most) = switch (isWide) {
      true => (2, 65535),
      false => (1, 255),
    };
    final grid = start + inputSize * components * width;
    final outputs = grid + mixes * 3 * width;
    final isBroken =
        sizes.first < 2 ||
        mixes > _maxMixes ||
        inputSize < 2 ||
        outputSize < 2 ||
        outputs + outputSize * 3 * width > data.lengthInBytes;
    if (isBroken) return null;
    double value(int place) => switch (isWide) {
      true => data.getUint16(place) / most,
      false => data.getUint8(place) / most,
    };
    IccCurve table(int from, int size) => IccCurve.table(
      Float64List.fromList([
        for (var i = 0; i < size; i++) value(from + i * width),
      ]),
    );
    final ends = [
      for (var n = 0; n < 3; n++)
        table(outputs + n * outputSize * width, outputSize),
    ];
    // In the older of the two ways to write Lab, 100 is not quite the end.
    final reach = switch (isWide) {
      true => 65535 / 65280,
      false => 1.0,
    };
    final colors = Float32List(mixes * 3);
    for (var i = 0; i < mixes * 3; i += 3) {
      _place(
        colors,
        i,
        ends[0](value(grid + i * width)) * reach,
        ends[1](value(grid + (i + 1) * width)) * reach,
        ends[2](value(grid + (i + 2) * width)) * reach,
        isLab: isLab,
      );
    }
    return IccLookup._(
      [
        for (var n = 0; n < components; n++)
          table(start + n * inputSize * width, inputSize),
      ],
      sizes,
      colors,
    );
  }

  /// `mAB `: curves, a grid, more curves, a matrix and curves again.
  static IccLookup? _readNew(
    ByteData data,
    int at,
    int components, {
    required bool isLab,
  }) {
    List<IccCurve>? curves(int entry, int count) {
      final offset = data.getUint32(at + entry);
      if (offset == 0) return List.filled(count, IccCurve.identity);
      final all = <IccCurve>[];
      var from = at + offset;
      while (all.length < count) {
        final read = IccCurve.read(data, from);
        if (read == null) return null;
        final (curve, end) = read;
        all.add(curve);
        from = at + ((end - at + 3) & ~3);
      }
      return all;
    }

    final ends = curves(12, 3);
    final middles = curves(20, 3);
    final starts = curves(28, components);
    final gridAt = data.getUint32(at + 24);
    if (ends == null || middles == null || starts == null || gridAt == 0) {
      return null;
    }
    final grid = at + gridAt;
    if (grid + 20 > data.lengthInBytes) return null;
    final sizes = [
      for (var n = 0; n < components; n++) data.getUint8(grid + n),
    ];
    final mixes = _count(sizes);
    final width = data.getUint8(grid + 16);
    final isBroken =
        sizes.any((size) => size < 2) ||
        mixes > _maxMixes ||
        width < 1 ||
        width > 2 ||
        grid + 20 + mixes * 3 * width > data.lengthInBytes;
    if (isBroken) return null;
    var matrix = const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0];
    final matrixAt = data.getUint32(at + 16);
    if (matrixAt != 0 && at + matrixAt + 48 <= data.lengthInBytes) {
      matrix = [
        for (var i = 0; i < 12; i++)
          data.getInt32(at + matrixAt + i * 4) / 65536,
      ];
    }
    final colors = Float32List(mixes * 3);
    final values = Float64List(3);
    for (var i = 0; i < mixes * 3; i += 3) {
      for (var n = 0; n < 3; n++) {
        final place = grid + 20 + (i + n) * width;
        values[n] = middles[n](switch (width) {
          2 => data.getUint16(place) / 65535,
          _ => data.getUint8(place) / 255,
        });
      }
      double mixed(int n) => ends[n](
        matrix[n * 3] * values[0] +
            matrix[n * 3 + 1] * values[1] +
            matrix[n * 3 + 2] * values[2] +
            matrix[9 + n],
      );
      _place(colors, i, mixed(0), mixed(1), mixed(2), isLab: isLab);
    }
    return IccLookup._(starts, sizes, colors);
  }

  /// Writes the sRGB of a color of the profile, whose parts are from 0 to 1.
  static void _place(
    Float32List colors,
    int at,
    double x,
    double y,
    double z, {
    required bool isLab,
  }) {
    final (r, g, b) = switch (isLab) {
      true => ScreenColor.lightOfLab(x * 100, y * 255 - 128, z * 255 - 128),
      false => ScreenColor.lightOf(
        x * 65535 / 32768,
        y * 65535 / 32768,
        z * 65535 / 32768,
      ),
    };
    colors[at] = ScreenColor.encode(r) * 255;
    colors[at + 1] = ScreenColor.encode(g) * 255;
    colors[at + 2] = ScreenColor.encode(b) * 255;
  }

  /// The color of [values] as `0xRRGGBB`.
  int rgbOf(List<double> values) {
    final count = _sizes.length;
    // Corners of the cell around the color, and how much each counts.
    final places = Int32List(1 << count);
    final weights = Float64List(1 << count)..[0] = 1;
    var corners = 1;
    for (var n = 0; n < count; n++) {
      final size = _sizes[n];
      final place = _inputs[n](values[n]).clamp(0.0, 1.0) * (size - 1);
      final low = place.floor().clamp(0, size - 2);
      final share = place - low;
      for (var i = corners - 1; i >= 0; i--) {
        final base = places[i] * size + low;
        final weight = weights[i];
        places[i] = base;
        weights[i] = weight * (1 - share);
        places[corners + i] = base + 1;
        weights[corners + i] = weight * share;
      }
      corners *= 2;
    }
    var r = 0.5;
    var g = 0.5;
    var b = 0.5;
    for (var i = 0; i < corners; i++) {
      final weight = weights[i];
      if (weight == 0) continue;
      final at = places[i] * 3;
      r += weight * _colors[at];
      g += weight * _colors[at + 1];
      b += weight * _colors[at + 2];
    }
    return (r.toInt() << 16) | (g.toInt() << 8) | b.toInt();
  }
}
