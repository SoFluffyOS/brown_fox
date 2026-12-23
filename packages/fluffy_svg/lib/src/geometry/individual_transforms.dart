import 'package:fluffy_svg/src/geometry/svg_separators.dart';

/// The CSS `translate`, `rotate` and `scale` properties (any may be `null`)
/// as one transform list, in the order CSS applies them before
/// `transform`; empty when none moves anything.
String individualTransforms(String? translate, String? rotate, String? scale) =>
    [
      if (translate case final value?) _translate(value),
      if (rotate case final value?) _rotate(value),
      if (scale case final value?) _scale(value),
    ].where((function) => function.isNotEmpty).join(' ');

List<String> _words(String value) => [
  for (final word in value.trim().split(svgSpaces))
    if (word.isNotEmpty) word,
];

String _translate(String value) {
  final parts = _words(value);
  if (parts.isEmpty || parts.first.toLowerCase() == 'none') return '';
  final y = switch (parts.length > 1) {
    true => parts[1],
    false => '0',
  };
  return 'translate(${parts[0]}, $y)';
}

/// A turn about the z axis; one about the x or y axis or another axis
/// does not move a flat drawing within its plane, and is left out.
String _rotate(String value) {
  final parts = _words(value);
  if (parts.isEmpty || parts.first.toLowerCase() == 'none') return '';
  if (parts.length == 1) return 'rotate(${parts[0]})';
  final axis = parts.where((part) => part.toLowerCase() == 'z');
  if (parts.length == 2 && axis.isNotEmpty) {
    return 'rotate(${parts.firstWhere((part) => part.toLowerCase() != 'z')})';
  }
  if (parts.length == 4 && parts[0] == '0' && parts[1] == '0') {
    return 'rotate(${parts[3]})';
  }
  return '';
}

String _scale(String value) {
  final parts = _words(value).map(_factor).toList();
  if (parts.isEmpty || parts.first.toLowerCase() == 'none') return '';
  final y = switch (parts.length > 1) {
    true => parts[1],
    false => parts[0],
  };
  return 'scale(${parts[0]}, $y)';
}

String _factor(String word) {
  if (!word.endsWith('%')) return word;
  final percent = double.tryParse(word.substring(0, word.length - 1));
  if (percent == null) return word;
  return '${percent / 100}';
}
