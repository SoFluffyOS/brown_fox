import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/icc_curve.dart';
import 'package:fluffy_pdf/src/graphics/icc_lookup.dart';
import 'package:fluffy_pdf/src/graphics/screen_color.dart';

/// What the components of a color look like, measured.
sealed class ColorProfile {
  const ColorProfile();

  int get components;

  /// The color of [values] as `0xRRGGBB`.
  int rgbOf(List<double> values);

  /// Reads an ICC profile. Returns null if it is damaged or of a kind that is
  /// not known.
  static ColorProfile? read(Uint8List bytes) {
    if (bytes.length < 132) return null;
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(36) != 0x61637370) return null; // acsp
    final tags = <int, int>{};
    final count = data.getUint32(128);
    for (var i = 0; i < count && 144 + i * 12 <= bytes.length; i++) {
      final at = 132 + i * 12;
      tags[data.getUint32(at)] = data.getUint32(at + 4);
    }
    final isLab = switch (data.getUint32(20)) {
      0x4C616220 => true, // Lab
      _ => false,
    };
    return switch (data.getUint32(16)) {
      0x47524159 => _readGray(data, tags), // GRAY
      0x52474220 =>
        _readRgb(data, tags) ?? _readLookup(data, tags, 3, isLab: isLab), // RGB
      0x434D594B => _readLookup(data, tags, 4, isLab: isLab), // CMYK
      _ => null,
    };
  }

  static IccCurve? _curve(ByteData data, int? at) {
    if (at == null) return null;
    return IccCurve.read(data, at)?.$1;
  }

  static ColorProfile? _readGray(ByteData data, Map<int, int> tags) {
    final curve = _curve(data, tags[0x6B545243]); // kTRC
    if (curve == null) return null;
    return GrayProfile(curve);
  }

  static ColorProfile? _readRgb(ByteData data, Map<int, int> tags) {
    final red = _curve(data, tags[0x72545243]); // rTRC
    final green = _curve(data, tags[0x67545243]); // gTRC
    final blue = _curve(data, tags[0x62545243]); // bTRC
    if (red == null || green == null || blue == null) return null;
    final matrix = List.filled(9, 0.0);
    const names = [0x7258595A, 0x6758595A, 0x6258595A]; // rXYZ, gXYZ, bXYZ
    for (final (column, name) in names.indexed) {
      final at = tags[name];
      if (at == null || at + 20 > data.lengthInBytes) return null;
      for (var row = 0; row < 3; row++) {
        matrix[row * 3 + column] = data.getInt32(at + 8 + row * 4) / 65536;
      }
    }
    return RgbProfile([red, green, blue], matrix);
  }

  static ColorProfile? _readLookup(
    ByteData data,
    Map<int, int> tags,
    int components, {
    required bool isLab,
  }) {
    final at = tags[0x41324230] ?? tags[0x41324231]; // A2B0, A2B1
    if (at == null) return null;
    final lookup = IccLookup.read(data, at, components, isLab: isLab);
    if (lookup == null) return null;
    return LookupProfile(components, lookup);
  }

  /// Whether no eye could tell this from sRGB.
  bool get isStandard {
    if (components > 3) return false;
    for (final color in const [
      [0.1, 0.1, 0.1], [0.25, 0.25, 0.25], [0.5, 0.5, 0.5], //
      [0.75, 0.75, 0.75], [1.0, 1.0, 1.0], [0.0, 0.0, 0.0],
      [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0],
      [0.8, 0.3, 0.1], [0.1, 0.6, 0.9],
    ]) {
      final values = color.sublist(0, components);
      final rgb = rgbOf(values);
      for (var n = 0; n < 3; n++) {
        final own = (rgb >> (16 - n * 8)) & 255;
        final plain = values[n % components] * 255;
        if ((own - plain).abs() > 2.6) return false;
      }
    }
    return true;
  }

  /// Turns [pixels], RGBA without transparency whose colors are of this
  /// profile, into sRGB.
  void convert(Uint32List pixels);
}

final class GrayProfile extends ColorProfile {
  const GrayProfile(this.curve);

  final IccCurve curve;

  @override
  int get components => 1;

  @override
  int rgbOf(List<double> values) =>
      ScreenColor.byteOf(curve(values[0])) * 0x010101;

  @override
  void convert(Uint32List pixels) {
    final table = Uint32List.fromList([
      for (var i = 0; i < 256; i++) rgbOf([i / 255]) | 0xFF000000,
    ]);
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = table[pixels[i] & 255];
    }
  }
}

/// Three lights, each with its own curve.
final class RgbProfile extends ColorProfile {
  RgbProfile(this.curves, List<double> matrix) : _matrix = _toScreen(matrix);

  final List<IccCurve> curves;

  /// From the lights of the profile to those of a screen.
  final Float64List _matrix;

  static Float64List _toScreen(List<double> matrix) {
    final out = Float64List(9);
    for (var column = 0; column < 3; column++) {
      final (r, g, b) = ScreenColor.lightOf(
        matrix[column],
        matrix[column + 3],
        matrix[column + 6],
      );
      out[column] = r;
      out[column + 3] = g;
      out[column + 6] = b;
    }
    return out;
  }

  @override
  int get components => 3;

  @override
  int rgbOf(List<double> values) => _mix(
    curves[0](values[0]),
    curves[1](values[1]),
    curves[2](values[2]),
  );

  int _mix(double r, double g, double b) {
    final m = _matrix;
    return (ScreenColor.byteOf(m[0] * r + m[1] * g + m[2] * b) << 16) |
        (ScreenColor.byteOf(m[3] * r + m[4] * g + m[5] * b) << 8) |
        ScreenColor.byteOf(m[6] * r + m[7] * g + m[8] * b);
  }

  @override
  void convert(Uint32List pixels) {
    final lights = Float64List(768);
    for (var i = 0; i < 768; i++) {
      lights[i] = curves[i >> 8]((i & 255) / 255);
    }
    // Neighbours are often the same color.
    var last = 0;
    var converted = 0;
    for (var i = 0; i < pixels.length; i++) {
      final pixel = pixels[i];
      if (pixel != last) {
        last = pixel;
        final rgb = _mix(
          lights[pixel & 255],
          lights[256 + ((pixel >> 8) & 255)],
          lights[512 + ((pixel >> 16) & 255)],
        );
        converted =
            0xFF000000 |
            ((rgb & 255) << 16) |
            (rgb & 0xFF00) |
            ((rgb >> 16) & 255);
      }
      pixels[i] = converted;
    }
  }
}

/// A printer, or a screen that is described like one.
final class LookupProfile extends ColorProfile {
  const LookupProfile(this.components, this.lookup);

  @override
  final int components;
  final IccLookup lookup;

  @override
  int rgbOf(List<double> values) => lookup.rgbOf(values);

  @override
  void convert(Uint32List pixels) {
    final values = Float64List(3);
    var last = 0;
    var converted = 0;
    for (var i = 0; i < pixels.length; i++) {
      final pixel = pixels[i];
      if (pixel != last) {
        last = pixel;
        for (var n = 0; n < 3; n++) {
          values[n] = ((pixel >> (n * 8)) & 255) / 255;
        }
        final rgb = lookup.rgbOf(values);
        converted =
            0xFF000000 |
            ((rgb & 255) << 16) |
            (rgb & 0xFF00) |
            ((rgb >> 16) & 255);
      }
      pixels[i] = converted;
    }
  }
}
