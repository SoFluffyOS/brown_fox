import 'dart:math' as math;

/// The 5 by 4 color matrices of SVG `feColorMatrix` and of the CSS filter
/// functions, in the form `ColorFilter.matrix` takes: rows for red, green,
/// blue and alpha, offsets in 0 to 255.
abstract final class SvgColorMatrix {
  /// The matrix that changes no color.
  static const List<double> identity = <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ];

  /// The matrix of an `feColorMatrix` of [type] with [values].
  static List<double> forPrimitive(String type, String? values) {
    final numbers = [
      for (final part in (values ?? '').trim().split(RegExp(r'[\s,]+')))
        ?double.tryParse(part),
    ];
    switch (type) {
      case 'saturate':
        return saturate(switch (numbers.isEmpty) {
          true => 1,
          false => numbers.first,
        });
      case 'hueRotate':
        return hueRotate(switch (numbers.isEmpty) {
          true => 0,
          false => numbers.first,
        });
      case 'luminanceToAlpha':
        return const <double>[
          0, 0, 0, 0, 0, //
          0, 0, 0, 0, 0,
          0, 0, 0, 0, 0,
          0.2125, 0.7154, 0.0721, 0, 0,
        ];
      default:
        if (numbers.length != 20) return identity;
        return [
          for (var index = 0; index < 20; index++)
            switch (index % 5 == 4) {
              true => numbers[index] * 255,
              false => numbers[index],
            },
        ];
    }
  }

  /// The matrix of `saturate([amount])`.
  static List<double> saturate(double amount) {
    final s = amount;
    return <double>[
      0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0, 0, //
      0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0, 0,
      0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  /// The matrix of `hue-rotate([degrees])`.
  static List<double> hueRotate(double degrees) {
    final angle = degrees * math.pi / 180;
    final c = math.cos(angle);
    final s = math.sin(angle);
    return <double>[
      0.213 + c * 0.787 - s * 0.213,
      0.715 - c * 0.715 - s * 0.715,
      0.072 - c * 0.072 + s * 0.928,
      0,
      0,
      0.213 - c * 0.213 + s * 0.143,
      0.715 + c * 0.285 + s * 0.140,
      0.072 - c * 0.072 - s * 0.283,
      0,
      0,
      0.213 - c * 0.213 - s * 0.787,
      0.715 - c * 0.715 + s * 0.715,
      0.072 + c * 0.928 + s * 0.072,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  /// The matrix of `grayscale([amount])`.
  static List<double> grayscale(double amount) {
    final a = 1 - amount.clamp(0.0, 1.0);
    return <double>[
      0.2126 + 0.7874 * a, 0.7152 - 0.7152 * a, 0.0722 - 0.0722 * a, 0, 0, //
      0.2126 - 0.2126 * a, 0.7152 + 0.2848 * a, 0.0722 - 0.0722 * a, 0, 0,
      0.2126 - 0.2126 * a, 0.7152 - 0.7152 * a, 0.0722 + 0.9278 * a, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  /// The matrix of `sepia([amount])`.
  static List<double> sepia(double amount) {
    final a = 1 - amount.clamp(0.0, 1.0);
    return <double>[
      0.393 + 0.607 * a, 0.769 - 0.769 * a, 0.189 - 0.189 * a, 0, 0, //
      0.349 - 0.349 * a, 0.686 + 0.314 * a, 0.168 - 0.168 * a, 0, 0,
      0.272 - 0.272 * a, 0.534 - 0.534 * a, 0.131 + 0.869 * a, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  /// The matrix of `invert([amount])`.
  static List<double> invert(double amount) {
    final a = amount.clamp(0.0, 1.0);
    final scale = 1 - 2 * a;
    return <double>[
      scale, 0, 0, 0, a * 255, //
      0, scale, 0, 0, a * 255,
      0, 0, scale, 0, a * 255,
      0, 0, 0, 1, 0,
    ];
  }

  /// The matrix of `brightness([amount])`.
  static List<double> brightness(double amount) => <double>[
    amount, 0, 0, 0, 0, //
    0, amount, 0, 0, 0,
    0, 0, amount, 0, 0,
    0, 0, 0, 1, 0,
  ];

  /// The matrix of `contrast([amount])`.
  static List<double> contrast(double amount) {
    final offset = (0.5 - 0.5 * amount) * 255;
    return <double>[
      amount, 0, 0, 0, offset, //
      0, amount, 0, 0, offset,
      0, 0, amount, 0, offset,
      0, 0, 0, 1, 0,
    ];
  }

  /// The matrix of `opacity([amount])`.
  static List<double> opacity(double amount) => <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, amount.clamp(0.0, 1.0), 0,
  ];
}
