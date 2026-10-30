import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/transform_list.dart';
import 'package:fluffy_render/src/layout/transform_matrix.dart';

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
  TransformMatrix? transformMatrix(
    AtomTable atoms, {
    required double width,
    required double height,
    required double rootFontSize,
    TransformList? animated,
  }) {
    final text = transformList(atoms, withTransform: animated == null);
    final own = switch (text) {
      final String value when value.toLowerCase() != 'none' =>
        TransformMatrix.parse(
          value,
          width: width,
          height: height,
          fontSize: fontSize,
          rootFontSize: rootFontSize,
        ),
      _ => null,
    };
    if (animated == null) return own;
    final moved = animated.toMatrix(
      width: width,
      height: height,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return switch (own) {
      final TransformMatrix before => before.multiply(moved),
      null => moved,
    };
  }

  /// The transform of a border box at ([left], [top]) of [width] by
  /// [height], about its `transform-origin`, in the coordinates the box is
  /// placed in, or `null` when it has none.
  TransformMatrix? boxTransform(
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
    final (originX, originY, originZ) = transformOrigin(atoms, width, height);
    return aboutPoint(matrix, left + originX, top + originY, originZ);
  }

  /// [matrix] applied about the point ([x], [y], [z]) instead of the
  /// origin.
  static TransformMatrix aboutPoint(
    TransformMatrix matrix,
    double x,
    double y, [
    double z = 0,
  ]) => TransformMatrix.translation(
    x,
    y,
    z,
  ).multiply(matrix).multiply(TransformMatrix.translation(-x, -y, -z));

  /// The `transform-origin` of a border box [width] by [height], from its
  /// top left corner, with its depth.
  (double, double, double) transformOrigin(
    AtomTable atoms,
    double width,
    double height,
  ) => _position(atoms, rawAtom(Prop.transformOrigin), width, height);

  /// The `perspective-origin` of a border box [width] by [height], from its
  /// top left corner.
  (double, double) perspectiveOrigin(
    AtomTable atoms,
    double width,
    double height,
  ) {
    final (x, y, _) = _position(
      atoms,
      rawAtom(Prop.perspectiveOrigin),
      width,
      height,
    );
    return (x, y);
  }

  /// A position written as `transform-origin` writes it: one to three
  /// words, keywords in either order, the third a depth.
  (double, double, double) _position(
    AtomTable atoms,
    int atom,
    double width,
    double height,
  ) {
    if (atom < 0) return (width / 2, height / 2, 0);
    final words = atoms
        .resolve(atom)
        .toLowerCase()
        .split(_spaces)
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
    var xWord = 'center';
    var yWord = 'center';
    switch (words.length) {
      case 0:
        break;
      case 1:
        switch (words.first) {
          case 'top' || 'bottom':
            yWord = words.first;
          default:
            xWord = words.first;
        }
      default:
        final swapped =
            words[0] == 'top' ||
            words[0] == 'bottom' ||
            words[1] == 'left' ||
            words[1] == 'right';
        (xWord, yWord) = switch (swapped) {
          true => (words[1], words[0]),
          false => (words[0], words[1]),
        };
    }
    final depth = switch (words.length > 2) {
      true => ValueParser.length(words[2])?.px ?? 0.0,
      false => 0.0,
    };
    return (axis(xWord, width), axis(yWord, height), depth);
  }

  static final RegExp _spaces = RegExp(r'\s+');

  /// Whether `perspective` is set: the children are seen from a distance.
  bool get hasPerspective => kindOf(Prop.perspective) == ValueKind.length;

  /// Whether the box is not drawn when its back faces the viewer.
  bool get hidesBackface => keywordOf(Prop.backfaceVisibility) == Kw.hidden;

  /// Whether the children share the box's 3D space: `preserve-3d`, unless
  /// the box groups what it holds into one picture first (it clips, fades,
  /// filters or masks it), which flattens it.
  bool get keeps3D {
    if (keywordOf(Prop.transformStyle) != Kw.preserve3d) return false;
    final groups =
        clipsContent ||
        opacity < 1 ||
        rawAtom(Prop.filter) >= 0 ||
        rawAtom(Prop.clipPath) >= 0 ||
        rawAtom(Prop.maskImage) >= 0;
    return !groups;
  }

  /// Whether the box is a containing block for the positioned boxes inside
  /// it because of how it is transformed: a transform, a perspective for
  /// its children, or a 3D space it shares with them.
  bool get containsByTransform =>
      hasTransform ||
      hasPerspective ||
      keywordOf(Prop.transformStyle) == Kw.preserve3d;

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
    if (parts.length > 2) return 'translate3d(${parts[0]}, $y, ${parts[2]})';
    return 'translate(${parts[0]}, $y)';
  }

  /// A turn about the z axis, the x or y axis, or any axis given as three
  /// numbers; the angle may come first or last.
  static String _rotate(String value) {
    final parts = _words(value);
    if (parts.length == 1) return 'rotate(${parts[0]})';
    final angleFirst =
        double.tryParse(parts[0]) == null &&
        !const {'x', 'y', 'z'}.contains(parts[0].toLowerCase());
    final angle = switch (angleFirst) {
      true => parts.first,
      false => parts.last,
    };
    final axis = switch (angleFirst) {
      true => parts.sublist(1),
      false => parts.sublist(0, parts.length - 1),
    };
    return switch (axis.length) {
      1 => switch (axis[0].toLowerCase()) {
        'x' => 'rotateX($angle)',
        'y' => 'rotateY($angle)',
        'z' => 'rotate($angle)',
        _ => '',
      },
      3 => 'rotate3d(${axis[0]}, ${axis[1]}, ${axis[2]}, $angle)',
      _ => '',
    };
  }

  static String _scale(String value) {
    final parts = _words(value).map(_factor).toList();
    if (parts.isEmpty) return '';
    final y = switch (parts.length > 1) {
      true => parts[1],
      false => parts[0],
    };
    if (parts.length > 2) return 'scale3d(${parts[0]}, $y, ${parts[2]})';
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
