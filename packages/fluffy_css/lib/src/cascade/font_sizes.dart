import 'package:fluffy_css/src/values/values.dart';

/// Font sizes as Chrome keeps them for the generic `monospace`, whose
/// default is 13px where every other family's is 16: a size taken from a
/// keyword is that keyword's size in the family's own table, and a size made
/// relative to one (by `em`, a percentage, `larger` or `smaller`) is scaled
/// by 13/16 where an element changes to or from `monospace`. A size set in
/// pixels, `rem` or `calc()` is kept.
///
/// The computed style keeps where its size came from in the font size's
/// number lane: the keyword's index, [relative], or [absolute].
abstract final class FontSizes {
  /// A size worked out from a keyword size by relative units.
  static const double relative = 0;

  /// A size set outright.
  static const double absolute = -1;

  /// The keyword sizes, `xx-small` to `xxx-large`, for families other than
  /// `monospace` and for it.
  static const List<double> _proportional = [9, 10, 13, 16, 18, 24, 32, 48];
  static const List<double> _monospace = [9, 10, 12, 13, 16, 20, 26, 39];

  static const double _fixedScale = 13 / 16;

  /// The index of `medium`, the initial size.
  static const double medium = 4;

  /// The size of keyword [index] (1 for `xx-small` to 8 for `xxx-large`)
  /// for a family that is or is not `monospace`.
  static double ofKeyword(int index, {required bool monospace}) {
    final table = switch (monospace) {
      true => _monospace,
      false => _proportional,
    };
    return table[(index - 1).clamp(0, table.length - 1)];
  }

  /// Where a font size set to [value] came from, for an element whose
  /// parent's size came from [parentOrigin].
  static double originOf(CssValue value, double parentOrigin) {
    if (value.number > 0) return value.number;
    final onlyEm =
        value.math == null &&
        value.px == 0 &&
        value.rem == 0 &&
        value.vw == 0 &&
        value.vh == 0 &&
        value.cqw == 0 &&
        value.cqh == 0 &&
        value.ch == 0;
    if (!onlyEm || parentOrigin < 0) return absolute;
    return relative;
  }

  /// The size an element whose size [px] came from [origin] takes when its
  /// family is [monospace] and its parent's is [parentMonospace].
  static double adjusted(
    double px,
    double origin, {
    required bool monospace,
    required bool parentMonospace,
  }) {
    if (origin < 0 || monospace == parentMonospace) return px;
    if (origin > 0) return ofKeyword(origin.toInt(), monospace: monospace);
    return switch (monospace) {
      true => px * _fixedScale,
      false => px / _fixedScale,
    };
  }

  /// Whether the family list [families] is the generic `monospace` alone,
  /// as `font-family: monospace` sets it; `Monaspace` stands for it in the
  /// user-agent sheet. `monospace, monospace` is not: pages write it to
  /// keep their own size.
  static bool isMonospace(String families) {
    var generic = 0;
    for (final part in families.split(',')) {
      final name = part.trim().toLowerCase();
      if (name.isEmpty || name == 'monaspace') continue;
      if (name != 'monospace') return false;
      generic++;
    }
    return generic <= 1 && families.trim().isNotEmpty;
  }
}
