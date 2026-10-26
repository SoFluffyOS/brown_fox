import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/transform_list.dart';
import 'package:fluffy_render/src/svg/svg_transform.dart';

/// A box's transform as CSS composes it: `translate`, `rotate` and `scale`,
/// in that order, then `transform`.
extension TransformStyle on ComputedStyle {
  /// Whether any of the transform properties is set, which also makes the
  /// box a stacking context and a containing block.
  bool get hasTransform =>
      rawAtom(Prop.transform) >= 0 || hasIndividualTransform;

  /// The matrix of the box's transform before its origin is applied, or
  /// `null` without one. An [animated] `transform`, as a running animation
  /// paints it, takes the place of the computed one.
  Affine? transformMatrix(
    AtomTable atoms, {
    required double width,
    required double height,
    required double rootFontSize,
    TransformList? animated,
  }) {
    final text = transformList(atoms, withTransform: animated == null);
    final own = switch (text) {
      final String value when value.toLowerCase() != 'none' => Affine.parse(
        value,
        width: width,
        height: height,
        fontSize: fontSize,
        rootFontSize: rootFontSize,
      ),
      _ => null,
    };
    if (animated == null) return own;
    final moved = animated.toAffine(
      width: width,
      height: height,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return switch (own) {
      final Affine before => before.multiply(moved),
      null => moved,
    };
  }

  /// The transform of a border box at ([left], [top]) of [width] by
  /// [height], about its `transform-origin`, in the coordinates the box is
  /// placed in, or `null` when it has none.
  Affine? boxTransform(
    AtomTable atoms, {
    required double left,
    required double top,
    required double width,
    required double height,
    required double rootFontSize,
    TransformList? animated,
  }) {
    final matrix = transformMatrix(
      atoms,
      width: width,
      height: height,
      rootFontSize: rootFontSize,
      animated: animated,
    );
    if (matrix == null || matrix.isIdentity) return null;
    var originX = width / 2;
    var originY = height / 2;
    final originAtom = rawAtom(Prop.transformOrigin);
    if (originAtom >= 0) {
      final words = atoms
          .resolve(originAtom)
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList();
      double axis(String word, double size) => switch (word) {
        'left' || 'top' => 0,
        'right' || 'bottom' => size,
        'center' => size / 2,
        _ => switch (ValueParser.length(word)) {
          final value? => value.percent * size / 100 + value.px,
          null => size / 2,
        },
      };
      if (words.isNotEmpty) originX = axis(words[0], width);
      if (words.length > 1) originY = axis(words[1], height);
    }
    return Affine.translate(left + originX, top + originY)
        .multiply(matrix)
        .multiply(Affine.translate(-(left + originX), -(top + originY)));
  }

  /// Whether `translate`, `rotate` or `scale` is set.
  bool get hasIndividualTransform =>
      rawAtom(Prop.translate) >= 0 ||
      rawAtom(Prop.rotate) >= 0 ||
      rawAtom(Prop.scale) >= 0;

  /// The transform functions of the box as one list, or `null` without any.
  /// Without [withTransform], only `translate`, `rotate` and `scale`, for an
  /// animated `transform` to follow.
  String? transformList(AtomTable atoms, {bool withTransform = true}) {
    String? text(int prop) => switch (rawAtom(prop)) {
      final atom when atom >= 0 => atoms.resolve(atom),
      _ => null,
    };
    final functions = [
      if (text(Prop.translate) case final value?) _translate(value),
      if (text(Prop.rotate) case final value?) _rotate(value),
      if (text(Prop.scale) case final value?) _scale(value),
      if (text(Prop.transform) case final value?
          when withTransform && value != 'none')
        value,
    ].where((function) => function.isNotEmpty).join(' ');
    return switch (functions.isEmpty) {
      true => null,
      false => functions,
    };
  }

  static String _translate(String value) {
    final parts = _words(value);
    if (parts.isEmpty) return '';
    final y = switch (parts.length > 1) {
      true => parts[1],
      false => '0',
    };
    return 'translate(${parts[0]}, $y)';
  }

  /// A turn about the z axis; turns about x or y are 3D and left out.
  static String _rotate(String value) {
    final parts = _words(value);
    final angle = switch (parts.length) {
      1 => parts[0],
      2 when parts[0].toLowerCase() == 'z' => parts[1],
      4 when _isZAxis(parts) => parts[3],
      _ => null,
    };
    if (angle == null) return '';
    return 'rotate($angle)';
  }

  static bool _isZAxis(List<String> parts) =>
      double.tryParse(parts[0]) == 0 &&
      double.tryParse(parts[1]) == 0 &&
      (double.tryParse(parts[2]) ?? 0) > 0;

  static String _scale(String value) {
    final parts = _words(value).map(_factor).toList();
    if (parts.isEmpty) return '';
    final y = switch (parts.length > 1) {
      true => parts[1],
      false => parts[0],
    };
    return 'scale(${parts[0]}, $y)';
  }

  /// A scale factor written as a percentage becomes a plain number.
  static String _factor(String word) {
    if (!word.endsWith('%')) return word;
    final percent = double.tryParse(word.substring(0, word.length - 1));
    if (percent == null) return word;
    return '${percent / 100}';
  }

  /// The words of [value], keeping a function such as `calc(1px + 2%)`
  /// whole.
  static List<String> _words(String value) {
    final out = <String>[];
    final word = StringBuffer();
    var depth = 0;
    for (final unit in value.codeUnits) {
      if (unit == 0x28) depth++;
      if (unit == 0x29) depth--;
      final splits = depth == 0 && (unit == 0x20 || unit == 0x09);
      if (!splits) {
        word.writeCharCode(unit);
        continue;
      }
      if (word.isNotEmpty) out.add(word.toString());
      word.clear();
    }
    if (word.isNotEmpty) out.add(word.toString());
    return out;
  }
}
