import 'package:fluffy_core/fluffy_core.dart';

/// One part of the editor a date or time input shows: a field, as wide as
/// the widest of [texts] (its placeholder and the values it takes) with a
/// pixel of padding on each side, or literal text between fields.
typedef DatePart = ({List<String> texts, bool field});

/// The picture a date or time input draws after its fields: a calendar,
/// or a clock for a time.
enum DatePicker { calendar, clock }

/// The fields of the editor a date, time, datetime-local, month or week
/// input shows, as Chrome lays them out in English (United States), and
/// the picker icon after them.
final class DateFields {
  const DateFields(this.parts, this.picker);

  final List<DatePart> parts;
  final DatePicker picker;

  /// The editor of the input [node], or `null` when it is no date or time
  /// input.
  static DateFields? of(DocumentArena arena, int node) {
    if (arena.tagAtom[node] != Atoms.input) return null;
    final type = arena.attribute(node, Atoms.typeAttr)?.trim().toLowerCase();
    if (type == null) return null;
    final step = _step(arena.attribute(node, arena.atoms.intern('step')));
    return switch (type) {
      'date' => const DateFields(_date, DatePicker.calendar),
      'datetime-local' => DateFields([
        ..._date,
        _literal(', '),
        ..._time(step),
      ], DatePicker.calendar),
      'month' => const DateFields(_month, DatePicker.calendar),
      'week' => const DateFields(_week, DatePicker.calendar),
      'time' => DateFields(_time(step), DatePicker.clock),
      _ => null,
    };
  }

  /// The `step` in seconds, 60 when it is not a positive number.
  static double _step(String? raw) {
    final value = double.tryParse(raw?.trim() ?? '');
    if (value == null || value <= 0 || !value.isFinite) return 60;
    return value;
  }

  static DatePart _field(List<String> texts) => (texts: texts, field: true);

  static DatePart _literal(String text) => (texts: [text], field: false);

  static const DatePart _year = (texts: ['yyyy', '0000'], field: true);

  static const List<DatePart> _date = [
    (texts: ['mm', '12'], field: true),
    (texts: ['/'], field: false),
    (texts: ['dd', '31'], field: true),
    (texts: ['/'], field: false),
    _year,
  ];

  static const List<DatePart> _month = [
    (
      texts: [
        '---------',
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ],
      field: true,
    ),
    (texts: [' '], field: false),
    _year,
  ];

  static const List<DatePart> _week = [
    (texts: ['Week '], field: false),
    (texts: ['--', '53'], field: true),
    (texts: [', '], field: false),
    _year,
  ];

  /// Hours and minutes, with seconds when [step] is not a whole number of
  /// minutes and milliseconds when it is not one of seconds, then the
  /// half of the day.
  static List<DatePart> _time(double step) => [
    _field(const ['--', '12']),
    _literal(':'),
    _field(const ['--', '59']),
    if (step % 60 != 0) ...[
      _literal(':'),
      _field(const ['--', '59']),
    ],
    if (step % 1 != 0) ...[
      _literal('.'),
      _field(const ['---', '999']),
    ],
    _literal(' '),
    _field(const ['--', 'AM', 'PM']),
  ];
}
