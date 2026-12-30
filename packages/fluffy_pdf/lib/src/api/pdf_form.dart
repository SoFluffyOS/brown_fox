/// What a form field is.
enum PdfFieldKind {
  text,
  checkBox,
  radio,
  comboBox,
  listBox,
  button,
  signature,
}

/// Something to choose in a field: what it stands for, and what it says.
typedef PdfChoice = ({String value, String label});

/// A place where a field is shown, in points from the top left corner of its
/// page. [choice] is what a check box or radio button stands for.
typedef PdfFieldBox = ({
  int page,
  double left,
  double top,
  double right,
  double bottom,
  String choice,
});

/// A field of a form, as it was when it was read.
final class PdfFormField {
  const PdfFormField({
    required this.name,
    required this.label,
    required this.kind,
    required this.values,
    required this.choices,
    required this.boxes,
    this.isReadOnly = false,
    this.isRequired = false,
    this.isMultiline = false,
    this.isPassword = false,
    this.isEditable = false,
    this.allowsSeveral = false,
    this.maxLength,
    this.textSize = 0,
    this.uri,
    this.isReset = false,
  });

  /// The name with the names of the groups it is in, such as `address.city`.
  final String name;

  /// What the document says about it for people, if anything.
  final String label;
  final PdfFieldKind kind;

  /// What is filled in or chosen. Empty if nothing is.
  final List<String> values;

  /// What there is to choose, for lists, check boxes and radio buttons.
  final List<PdfChoice> choices;

  /// Where it is. Radio buttons have a box for each choice.
  final List<PdfFieldBox> boxes;
  final bool isReadOnly;
  final bool isRequired;
  final bool isMultiline;
  final bool isPassword;

  /// Whether a combo box takes other text than its choices.
  final bool isEditable;

  /// Whether several choices of a list can be chosen.
  final bool allowsSeveral;

  /// The most letters it takes, or null.
  final int? maxLength;

  /// The size of its text in points, or 0 if it fits itself to the box.
  final double textSize;

  /// Where a button leads.
  final String? uri;

  /// Whether a button clears the form.
  final bool isReset;

  String get value => values.firstOrNull ?? '';

  /// Whether a check box is on, or anything is filled in.
  bool get isFilled => values.isNotEmpty;

  @override
  String toString() => 'PdfFormField($name: ${values.join(', ')})';
}
