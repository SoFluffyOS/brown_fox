import 'package:fluffy_js/src/intl/number_format.dart';

/// A piece of a relative time phrase; number parts name their [unit].
typedef RelativePart = ({String type, String value, String? unit});

/// `Intl.RelativeTimeFormat` phrases in English: "in 3 days", "yesterday".
abstract final class RelativeTime {
  static const units = [
    'second',
    'minute',
    'hour',
    'day',
    'week',
    'month',
    'quarter',
    'year',
  ];

  static const _long = {
    'second': ('second', 'seconds'),
    'minute': ('minute', 'minutes'),
    'hour': ('hour', 'hours'),
    'day': ('day', 'days'),
    'week': ('week', 'weeks'),
    'month': ('month', 'months'),
    'quarter': ('quarter', 'quarters'),
    'year': ('year', 'years'),
  };

  static const _short = {
    'second': ('sec.', 'sec.'),
    'minute': ('min.', 'min.'),
    'hour': ('hr.', 'hr.'),
    'day': ('day', 'days'),
    'week': ('wk.', 'wk.'),
    'month': ('mo.', 'mo.'),
    'quarter': ('qtr.', 'qtrs.'),
    'year': ('yr.', 'yr.'),
  };

  static const _narrow = {
    'second': 's',
    'minute': 'm',
    'hour': 'h',
    'day': 'd',
    'week': 'w',
    'month': 'mo',
    'quarter': 'q',
    'year': 'y',
  };

  /// Words for -1, 0 and 1 with `numeric: 'auto'`.
  static const _auto = {
    'second': (null, 'now', null),
    'minute': (null, 'this minute', null),
    'hour': (null, 'this hour', null),
    'day': ('yesterday', 'today', 'tomorrow'),
    'week': ('last week', 'this week', 'next week'),
    'month': ('last month', 'this month', 'next month'),
    'quarter': ('last quarter', 'this quarter', 'next quarter'),
    'year': ('last year', 'this year', 'next year'),
  };

  static const _autoShort = {
    'week': ('last wk.', 'this wk.', 'next wk.'),
    'month': ('last mo.', 'this mo.', 'next mo.'),
    'quarter': ('last qtr.', 'this qtr.', 'next qtr.'),
    'year': ('last yr.', 'this yr.', 'next yr.'),
  };

  /// The singular unit name for [unit], accepting plural spellings.
  static String? canonical(String unit) {
    final singular = switch (unit.endsWith('s')) {
      true => unit.substring(0, unit.length - 1),
      false => unit,
    };
    if (_long.containsKey(singular)) return singular;
    return null;
  }

  /// The phrase as parts. [number] formats the quantity.
  static List<RelativePart> format({
    required double value,
    required String unit,
    required String style,
    required String numeric,
    required List<Part> Function(double absolute) number,
  }) {
    final past = value < 0 || (value == 0 && value.isNegative);
    if (numeric == 'auto' && (value == -1 || value == 0 || value == 1)) {
      final table = switch (style) {
        'long' => _auto,
        _ => {..._auto, ..._autoShort},
      };
      final words = table[unit];
      if (words != null) {
        final word = switch (value) {
          -1 => words.$1,
          1 => words.$3,
          _ => words.$2,
        };
        if (word != null) return [(type: 'literal', value: word, unit: null)];
      }
    }
    final absolute = value.abs();
    final parts = number(
      absolute,
    ).map((part) => (type: part.type, value: part.value, unit: unit)).toList();
    final singular = absolute == 1;
    final String name;
    switch (style) {
      case 'narrow':
        name = _narrow[unit] ?? unit;
      case 'short':
        final forms = _short[unit] ?? (unit, unit);
        name = switch (singular) {
          true => forms.$1,
          false => forms.$2,
        };
      default:
        final forms = _long[unit] ?? (unit, unit);
        name = switch (singular) {
          true => forms.$1,
          false => forms.$2,
        };
    }
    final gap = switch (style) {
      'narrow' => '',
      _ => ' ',
    };
    final out = <RelativePart>[];
    if (!past) out.add((type: 'literal', value: 'in ', unit: null));
    out.addAll(parts);
    out.add((
      type: 'literal',
      value: switch (past) {
        true => '$gap$name ago',
        false => '$gap$name',
      },
      unit: null,
    ));
    return out;
  }
}
