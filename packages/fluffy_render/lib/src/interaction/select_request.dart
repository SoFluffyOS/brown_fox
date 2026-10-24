/// One choice of a `<select>` as its popup lists it.
final class SelectChoice {
  const SelectChoice({
    required this.option,
    required this.label,
    required this.selected,
    required this.disabled,
    this.group,
  });

  /// The `<option>` element.
  final int option;

  final String label;
  final bool selected;
  final bool disabled;

  /// The label of the `<optgroup>` it is in, or `null`.
  final String? group;
}

/// A `<select>` that asks to show its choices, from a click or a key.
final class SelectRequest {
  const SelectRequest({
    required this.select,
    required this.choices,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.fontSize,
  });

  final int select;
  final List<SelectChoice> choices;

  /// The select's border box in document coordinates, for the popup to
  /// open beside.
  final double left;
  final double top;
  final double width;
  final double height;

  /// The select's font size, which the popup's lines follow.
  final double fontSize;
}
