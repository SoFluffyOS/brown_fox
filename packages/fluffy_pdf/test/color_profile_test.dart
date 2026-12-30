import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/icc_curve.dart';
import 'package:fluffy_pdf/src/graphics/icc_lookup.dart';
import 'package:fluffy_pdf/src/graphics/screen_color.dart';
import 'package:flutter_test/flutter_test.dart';

/// Puts a profile together from its tags.
Uint8List _profile(
  String space,
  String connection,
  Map<String, List<int>> tags,
) {
  final out = BytesBuilder();
  void number(int value) => out.add([
    (value >> 24) & 255,
    (value >> 16) & 255,
    (value >> 8) & 255,
    value & 255,
  ]);
  out
    ..add(List.filled(16, 0))
    ..add(space.codeUnits)
    ..add(connection.codeUnits)
    ..add(List.filled(12, 0))
    ..add('acsp'.codeUnits)
    ..add(List.filled(88, 0));
  number(tags.length);
  var at = 132 + tags.length * 12;
  for (final MapEntry(:key, :value) in tags.entries) {
    out.add(key.codeUnits);
    number(at);
    number(value.length);
    at += value.length;
  }
  tags.values.forEach(out.add);
  return out.toBytes();
}

List<int> _fixed(double value) {
  final number = (value * 65536).round();
  return [for (var i = 24; i >= 0; i -= 8) (number >> i) & 255];
}

List<int> _xyz(double x, double y, double z) => [
  ...'XYZ '.codeUnits,
  0, 0, 0, 0, //
  ..._fixed(x), ..._fixed(y), ..._fixed(z),
];

List<int> _gamma(double gamma) => [
  ...'curv'.codeUnits,
  0, 0, 0, 0, 0, 0, 0, 1, //
  (gamma * 256).round() >> 8, (gamma * 256).round() & 255,
  0, 0,
];

/// The curve of sRGB as a formula.
List<int> get _standardCurve => [
  ...'para'.codeUnits,
  0, 0, 0, 0, 0, 3, 0, 0, //
  ..._fixed(2.4),
  ..._fixed(1 / 1.055),
  ..._fixed(0.055 / 1.055),
  ..._fixed(1 / 12.92),
  ..._fixed(0.04045),
];

Map<String, List<int>> _screen(List<int> curve) => {
  'rXYZ': _xyz(0.4361, 0.2225, 0.0139),
  'gXYZ': _xyz(0.3851, 0.7169, 0.0971),
  'bXYZ': _xyz(0.1431, 0.0606, 0.7139),
  'rTRC': curve,
  'gTRC': curve,
  'bTRC': curve,
};

void main() {
  test('knows sRGB whatever it is called', () {
    final standard = ColorProfile.read(
      _profile('RGB ', 'XYZ ', _screen(_standardCurve)),
    );
    expect(standard?.isStandard, isTrue);
    final bright = ColorProfile.read(
      _profile('RGB ', 'XYZ ', _screen(_gamma(1.8))),
    );
    expect(bright?.isStandard, isFalse);
    // 0.5 to the power of 1.8 is 0.287, which is 0.573 on the screen.
    expect(bright?.rgbOf([0.5, 0.5, 0.5]), 0x929292);
    expect(bright?.rgbOf([1, 1, 1]), 0xFFFFFF);
  });

  test('converts pixels like single colors', () {
    final profile = ColorProfile.read(
      _profile('RGB ', 'XYZ ', _screen(_gamma(1.8))),
    );
    if (profile == null) return fail('The profile was not read.');
    // R 200, G 100, B 50.
    final pixels = Uint32List.fromList([0xFF3264C8, 0xFF3264C8]);
    profile.convert(pixels);
    final rgb = profile.rgbOf([200 / 255, 100 / 255, 50 / 255]);
    expect(pixels[1] & 255, rgb >> 16);
    expect((pixels[1] >> 8) & 255, (rgb >> 8) & 255);
    expect((pixels[1] >> 16) & 255, rgb & 255);
    expect(pixels[0], pixels[1]);
  });

  test('reads gray', () {
    final gray = ColorProfile.read(
      _profile('GRAY', 'XYZ ', {'kTRC': _gamma(1)}),
    );
    // Half the light is far more than half of the value.
    expect(gray?.rgbOf([0.5]), 0xBCBCBC);
  });

  test('looks inks up in a table', () {
    // Two steps for each ink. L is 0 with black, or falls by 50 with cyan.
    final grid = [
      for (var mix = 0; mix < 16; mix++) ...[
        switch ((mix & 1 != 0, mix & 8 != 0)) {
          (true, _) => 0,
          (_, true) => 128,
          _ => 255,
        },
        128, 128, //
      ],
    ];
    final straight = [for (var i = 0; i < 256; i++) i];
    final table = [
      ...'mft1'.codeUnits,
      0, 0, 0, 0, 4, 3, 2, 0, //
      ...List.filled(36, 0),
      for (var n = 0; n < 4; n++) ...straight,
      ...grid,
      for (var n = 0; n < 3; n++) ...straight,
    ];
    final press = ColorProfile.read(
      _profile('CMYK', 'Lab ', {'A2B0': table}),
    );
    expect(press, isA<LookupProfile>());
    expect(press?.rgbOf([0, 0, 0, 0]), 0xFFFFFF);
    // It has more components than any color of the screen.
    expect(press?.isStandard, isFalse);
    expect(press?.rgbOf([0, 0, 0, 1]), 0);
    final cyan = press?.rgbOf([1, 0, 0, 0]) ?? 0;
    // L of 50 is 119 on the screen.
    expect(cyan & 255, closeTo(119, 2));
    final half = press?.rgbOf([0.5, 0, 0, 0]) ?? 0;
    expect(half & 255, closeTo((255 + 119) / 2, 2));
  });

  test('mixes inks as a printer would', () {
    expect(DeviceCmyk.convert(0, 0, 0, 0), 0xFFFFFF);
    expect(DeviceCmyk.convert(0, 0, 0, 1), 0x231F20);
    expect(DeviceCmyk.convert(1, 0, 0, 0), 0x00AEEF);
    expect(DeviceCmyk.convert(0, 1, 0, 0), 0xED028C);
    // Out of range counts as none or all.
    expect(DeviceCmyk.convert(-1, 2, 0, double.nan), 0xED028C);
    // More ink is never lighter.
    var before = 255;
    for (var i = 0; i <= 100; i++) {
      final gray = DeviceCmyk.convert(0, 0, 0, i / 100) & 255;
      expect(gray, lessThanOrEqualTo(before));
      expect(before - gray, lessThan(8));
      before = gray;
    }
  });

  test('damaged profiles count as none', () {
    final whole = _profile('RGB ', 'XYZ ', _screen(_gamma(1.8)));
    for (var length = 0; length < whole.length - 1; length += 7) {
      expect(ColorProfile.read(whole.sublist(0, length)), isNull);
    }
    final empty = ByteData(80);
    expect(IccLookup.read(empty, 0, 4, isLab: true), isNull);
    expect(IccCurve.read(empty, 0), isNull);
  });

  test('white stays white under any light', () {
    // The columns add up to the white of a screen, D65.
    final adapted = ScreenColor.adapt(
      const [
        0.4124,
        0.3576,
        0.1805,
        0.2126,
        0.7152,
        0.0722,
        0.0193,
        0.1192,
        0.9505,
      ],
      const [0.9505, 1, 1.089],
    );
    final profile = RgbProfile(
      List.filled(3, const IccCurve.gamma(2.2)),
      adapted,
    );
    expect(profile.rgbOf([1, 1, 1]), 0xFFFFFF);
    final red = profile.rgbOf([1, 0, 0]);
    expect(red >> 16, greaterThan(252));
    expect(red & 0xFFFF, lessThan(0x0400));
  });
}
