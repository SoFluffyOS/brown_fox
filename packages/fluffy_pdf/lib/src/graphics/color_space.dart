import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/graphics/cmyk_data.dart';
import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/graphics/function.dart';
import 'package:fluffy_pdf/src/graphics/icc_curve.dart';
import 'package:fluffy_pdf/src/graphics/screen_color.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

int _byte(double value) {
  if (!(value > 0)) return 0;
  if (value >= 1) return 255;
  return (value * 255 + 0.5).toInt();
}

/// Turns the components of a color into sRGB.
sealed class PdfColorSpace {
  const PdfColorSpace(this.components);

  static const PdfColorSpace gray = DeviceGray();
  static const PdfColorSpace rgb = DeviceRgb();
  static const PdfColorSpace cmyk = DeviceCmyk();

  final int components;

  /// The color of [values] as `0xRRGGBB`.
  int rgbOf(List<double> values);

  /// The color a space starts with.
  List<double> get initial => List.filled(components, 0);

  /// The range of each component in an image without a `/Decode` array.
  List<double> defaultDecode(int bits) => [
    for (var i = 0; i < components; i++) ...[0.0, 1.0],
  ];

  /// What came of the profiles that were read, by their streams.
  static final Expando<({PdfColorSpace? space})> _measured = Expando();

  static ({PdfColorSpace? space}) _readProfile(PdfStream stream) {
    try {
      final profile = ColorProfile.read(decodeStream(stream).bytes);
      if (profile != null) return (space: _spaceOf(profile));
    } on RangeError {
      // A damaged profile counts as none.
    }
    return (space: null);
  }

  /// Most profiles are sRGB, which needs no work.
  static PdfColorSpace _spaceOf(ColorProfile profile) {
    if (!profile.isStandard) return ProfiledSpace(profile);
    return switch (profile.components) {
      1 => gray,
      _ => rgb,
    };
  }

  static PdfColorSpace _calibrated(PdfDict dict) {
    final white = dict.numbers('WhitePoint');
    final gamma = dict.numbers('Gamma');
    final columns = dict.numbers('Matrix');
    if (white == null || white.length < 3 || white.any((part) => part <= 0)) {
      return rgb;
    }
    final matrix = switch (columns) {
      [
        final xa,
        final ya,
        final za, //
        final xb,
        final yb,
        final zb,
        final xc,
        final yc,
        final zc,
      ] =>
        [xa, xb, xc, ya, yb, yc, za, zb, zc],
      _ => const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
    };
    return _spaceOf(
      RgbProfile(
        [
          for (var n = 0; n < 3; n++)
            IccCurve.gamma(gamma?.elementAtOrNull(n) ?? 1),
        ],
        ScreenColor.adapt(matrix, white),
      ),
    );
  }

  /// Reads the color space [value]. Names are looked up in [resources].
  static PdfColorSpace? parse(
    Object? value,
    PdfDict? resources, [
    int depth = 0,
  ]) {
    if (depth > 8) return null;
    if (value is PdfName) {
      switch (value.value) {
        case 'DeviceGray' || 'G' || 'CalGray':
          return gray;
        case 'DeviceRGB' || 'RGB' || 'CalRGB':
          return rgb;
        case 'DeviceCMYK' || 'CMYK':
          return cmyk;
        case 'Pattern':
          return const PatternSpace(null);
      }
      final named = resources?.dict('ColorSpace')?[value.value];
      if (named == null) return null;
      return parse(named, resources, depth + 1);
    }
    if (value is! List<Object?> || value.isEmpty || resources == null) {
      return null;
    }
    final resolver = resources.resolver;
    Object? at(int index) => switch (index < value.length) {
      true => resolver.resolve(value[index]),
      false => null,
    };
    final kind = at(0);
    if (kind is! PdfName) return null;
    switch (kind.value) {
      case 'ICCBased':
        final profile = at(1);
        if (profile is! PdfStream) return null;
        final count = profile.dict.integer('N');
        final measured = _measured[profile] ??= _readProfile(profile);
        if (measured.space case final space? when space.components == count) {
          return space;
        }
        final alternate = parse(
          profile.dict['Alternate'],
          resources,
          depth + 1,
        );
        if (alternate is LabSpace && alternate.components == count) {
          return alternate;
        }
        return switch (count) {
          1 => gray,
          3 => rgb,
          4 => cmyk,
          _ => alternate,
        };
      case 'CalGray':
        final dict = at(1);
        if (dict is! PdfDict) return gray;
        final gamma = dict.number('Gamma') ?? 1;
        return _spaceOf(GrayProfile(IccCurve.gamma(gamma)));
      case 'CalRGB':
        final dict = at(1);
        if (dict is! PdfDict) return rgb;
        return _calibrated(dict);
      case 'Lab':
        final dict = at(1);
        if (dict is! PdfDict) return null;
        return LabSpace(
          dict.numbers('Range') ?? const [-100, 100, -100, 100],
        );
      case 'Indexed' || 'I':
        final base = parse(at(1), resources, depth + 1);
        final last = at(2);
        final table = switch (at(3)) {
          final PdfStream stream => decodeStream(stream).bytes,
          final PdfString string => string.bytes,
          _ => null,
        };
        if (base == null || last is! num || table == null) return null;
        return IndexedSpace(base, last.toInt().clamp(0, 255), table);
      case 'Separation' || 'DeviceN':
        final base = parse(at(2), resources, depth + 1);
        final tint = PdfFunction.parse(at(3));
        if (base == null) return null;
        final names = switch (at(1)) {
          final List<Object?> list => list,
          final single => [single],
        };
        final isNone = names.every(
          (name) => name is PdfName && name.value == 'None',
        );
        return TintSpace(names.length, base, tint, isNone: isNone);
      case 'Pattern':
        return PatternSpace(parse(at(1), resources, depth + 1));
    }
    return parse(kind, resources, depth + 1);
  }
}

final class DeviceGray extends PdfColorSpace {
  const DeviceGray() : super(1);

  @override
  int rgbOf(List<double> values) => _byte(values[0]) * 0x010101;
}

final class DeviceRgb extends PdfColorSpace {
  const DeviceRgb() : super(3);

  @override
  int rgbOf(List<double> values) =>
      (_byte(values[0]) << 16) | (_byte(values[1]) << 8) | _byte(values[2]);
}

final class DeviceCmyk extends PdfColorSpace {
  const DeviceCmyk() : super(4);

  @override
  List<double> get initial => [0, 0, 0, 1];

  @override
  int rgbOf(List<double> values) =>
      convert(values[0], values[1], values[2], values[3]);

  static final Uint8List _table = base64Decode(cmykColors);

  /// Mixes the colors that printed inks have. The plain formula gives far
  /// brighter ones.
  static int convert(double cyan, double magenta, double yellow, double black) {
    // Each ink is somewhere between two of the nine strengths in the table.
    var c = _strength(cyan);
    var m = _strength(magenta);
    var y = _strength(yellow);
    var k = _strength(black);
    final table = _table;
    var at =
        c.toInt() * 2187 + m.toInt() * 243 + y.toInt() * 27 + k.toInt() * 3;
    c -= c.toInt();
    m -= m.toInt();
    y -= y.toInt();
    k -= k.toInt();
    var red = 0.0;
    var green = 0.0;
    var blue = 0.0;
    var left = 1.0;
    // The five nearest mixes make up the color. They are found by adding the
    // inks one by one, the strongest first.
    while (true) {
      var step = 0;
      var share = 0.0;
      if (c > share) {
        share = c;
        step = 2187;
      }
      if (m > share) {
        share = m;
        step = 243;
      }
      if (y > share) {
        share = y;
        step = 27;
      }
      if (k > share) {
        share = k;
        step = 3;
      }
      final part = left - share;
      red += part * table[at];
      green += part * table[at + 1];
      blue += part * table[at + 2];
      if (step == 0) break;
      left = share;
      at += step;
      switch (step) {
        case 2187:
          c = 0;
        case 243:
          m = 0;
        case 27:
          y = 0;
        default:
          k = 0;
      }
    }
    return ((red + 0.5).toInt() << 16) |
        ((green + 0.5).toInt() << 8) |
        (blue + 0.5).toInt();
  }

  static double _strength(double value) {
    if (!(value > 0)) return 0;
    if (value >= 1) return 8;
    // The last step is one shorter: 224 to 255.
    final at = value * 255 / 32;
    if (at <= 7) return at;
    return 7 + (value * 255 - 224) / 31;
  }
}

/// Colors that were measured on some device.
final class ProfiledSpace extends PdfColorSpace {
  ProfiledSpace(this.profile) : super(profile.components);

  final ColorProfile profile;

  @override
  List<double> get initial => switch (components) {
    4 => [0, 0, 0, 1],
    _ => super.initial,
  };

  @override
  int rgbOf(List<double> values) => profile.rgbOf(values);
}

final class LabSpace extends PdfColorSpace {
  const LabSpace(this.range) : super(3);

  final List<double> range;

  @override
  List<double> defaultDecode(int bits) => [0, 100, ...range];

  @override
  int rgbOf(List<double> values) {
    // Relative to white, so that white stays white on the screen.
    final (r, g, b) = ScreenColor.lightOfLab(values[0], values[1], values[2]);
    return (ScreenColor.byteOf(r) << 16) |
        (ScreenColor.byteOf(g) << 8) |
        ScreenColor.byteOf(b);
  }
}

final class IndexedSpace extends PdfColorSpace {
  IndexedSpace(this.base, this.last, Uint8List table)
    : palette = Int32List(last + 1),
      super(1) {
    final count = base.components;
    final decode = base.defaultDecode(8);
    final values = List<double>.filled(count, 0);
    for (var i = 0; i <= last; i++) {
      for (var n = 0; n < count; n++) {
        final at = i * count + n;
        final byte = switch (at < table.length) {
          true => table[at],
          false => 0,
        };
        values[n] =
            decode[n * 2] + byte / 255 * (decode[n * 2 + 1] - decode[n * 2]);
      }
      palette[i] = base.rgbOf(values);
    }
  }

  final PdfColorSpace base;
  final int last;
  final Int32List palette;

  @override
  List<double> defaultDecode(int bits) => [0, ((1 << bits) - 1).toDouble()];

  @override
  int rgbOf(List<double> values) => palette[values[0].round().clamp(0, last)];
}

/// `Separation` and `DeviceN`: inks given as a mix in another space.
final class TintSpace extends PdfColorSpace {
  TintSpace(super.components, this.base, this.tint, {required this.isNone});

  final PdfColorSpace base;
  final PdfFunction? tint;

  /// Whether this ink never shows.
  final bool isNone;

  @override
  List<double> get initial => List.filled(components, 1);

  @override
  int rgbOf(List<double> values) {
    final function = tint;
    if (function == null) return _byte(1 - values[0]) * 0x010101;
    final mixed = function(values);
    if (mixed.length < base.components) return 0;
    return base.rgbOf(mixed);
  }
}

final class PatternSpace extends PdfColorSpace {
  const PatternSpace(this.base) : super(0);

  /// The space of the color that an uncolored pattern is drawn with.
  final PdfColorSpace? base;

  @override
  int rgbOf(List<double> values) => 0;
}
