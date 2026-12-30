import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Bits of `/Ff`.
const int fieldReadOnly = 1;
const int fieldRequired = 1 << 1;
const int fieldMultiline = 1 << 12;
const int fieldPassword = 1 << 13;
const int fieldRadio = 1 << 15;
const int fieldPushButton = 1 << 16;
const int fieldCombo = 1 << 17;
const int fieldEditable = 1 << 18;
const int fieldMultiSelect = 1 << 21;
const int fieldComb = 1 << 24;

/// The value of [key] in a field or in the fields above it.
Object? inheritedValue(PdfDict item, String key) {
  PdfDict? field = item;
  for (var depth = 0; field != null && depth < 16; depth++) {
    final value = field[key];
    if (value != null) return value;
    field = field.dict('Parent');
  }
  return null;
}

int fieldFlags(PdfDict item) => switch (inheritedValue(item, 'Ff')) {
  final num value => value.toInt(),
  _ => 0,
};

/// The text of a string, a name, or a stream with a long text.
String textOf(Object? value) => switch (value) {
  final PdfString string => string.text,
  PdfName(:final value) => value,
  PdfStream(:final rawBytes, :final dict) when !dict.has('Filter') => PdfString(
    rawBytes,
  ).text,
  _ => '',
};

/// The choices of a list: what each stands for and what it says.
List<({String value, String label})> fieldChoices(PdfDict item) {
  final options = inheritedValue(item, 'Opt');
  if (options is! List<Object?>) return const [];
  return [
    for (final option in options)
      switch (item.resolver.resolve(option)) {
        [final value, final label, ...] => (
          value: textOf(item.resolver.resolve(value)),
          label: textOf(item.resolver.resolve(label)),
        ),
        final single => (value: textOf(single), label: textOf(single)),
      },
  ];
}

/// What is filled in or chosen.
List<String> fieldValues(PdfDict item) {
  final value = inheritedValue(item, 'V');
  if (value is List<Object?>) {
    return [for (final part in value) textOf(item.resolver.resolve(part))];
  }
  final text = textOf(value);
  if (text.isEmpty) return const [];
  return [text];
}

/// The name of the state in which [widget] is on.
String onState(PdfDict widget) {
  final looks = widget.dict('AP');
  for (final kind in const ['N', 'D']) {
    if (looks?[kind] case PdfDict(:final entries)) {
      for (final state in entries.keys) {
        if (state != 'Off') return state;
      }
    }
  }
  return switch (widget.name('AS')) {
    final state? when state != 'Off' => state,
    _ => 'Yes',
  };
}

/// The text in [item] if it is a text field without a secret.
String fieldText(PdfDict item) {
  if (textOf(inheritedValue(item, 'FT')) != 'Tx') return '';
  if (fieldFlags(item) & fieldPassword != 0) return '';
  return textOf(inheritedValue(item, 'V'));
}
