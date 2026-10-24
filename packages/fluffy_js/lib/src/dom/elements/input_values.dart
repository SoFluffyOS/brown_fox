/// The value rules of `<input>` types: sanitizing, and the conversions
/// behind `valueAsNumber`, `valueAsDate` and `stepUp`.
abstract final class InputValues {
  static final _number = RegExp(
    r'^-?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][-+]?\d+)?$',
  );
  static final _date = RegExp(r'^(\d{4,})-(\d{2})-(\d{2})$');
  static final _month = RegExp(r'^(\d{4,})-(\d{2})$');
  static final _week = RegExp(r'^(\d{4,})-W(\d{2})$');
  static final _time = RegExp(
    r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?$',
  );
  static final _color = RegExp(r'^#[0-9a-fA-F]{6}$');
  static final _newlines = RegExp('[\r\n]');

  static const _millisPerDay = 86400000;
  static const _millisPerWeek = 604800000;

  /// Types whose value is a number, a date or a time.
  static const numeric = {
    'number',
    'range',
    'date',
    'month',
    'week',
    'time',
    'datetime-local',
  };

  /// Types whose `valueAsDate` is a `Date`.
  static const dated = {'date', 'month', 'week', 'time'};

  /// Types with a text selection script can read and set.
  static const selectable = {'text', 'search', 'url', 'tel', 'password'};

  /// [value] cleaned the way the [type] input stores it. [range] gives a
  /// range input's minimum, maximum and step.
  static String sanitize(
    String type,
    String value, {
    ({double min, double max, double? step})? range,
  }) {
    switch (type) {
      case 'text' || 'search' || 'tel' || 'password':
        return value.replaceAll(_newlines, '');
      case 'url' || 'email':
        return value.replaceAll(_newlines, '').trim();
      case 'number':
        return switch (_number.hasMatch(value)) {
          true => value,
          false => '',
        };
      case 'range':
        return _range(value, range ?? (min: 0, max: 100, step: 1));
      case 'color':
        return switch (_color.hasMatch(value)) {
          true => value.toLowerCase(),
          false => '#000000',
        };
      case 'date' || 'month' || 'week' || 'time':
        return switch (toNumber(type, value)) {
          final double number when number.isNaN => '',
          _ => value,
        };
      case 'datetime-local':
        final normalized = value.replaceFirst(' ', 'T');
        return switch (toNumber(type, normalized).isNaN) {
          true => '',
          false => normalized,
        };
    }
    return value;
  }

  static String _range(
    String value,
    ({double min, double max, double? step}) limits,
  ) {
    final max = switch (limits.max < limits.min) {
      true => limits.min,
      false => limits.max,
    };
    var number = switch (_number.hasMatch(value)) {
      true => double.parse(value),
      false => limits.min + (max - limits.min) / 2,
    };
    if (limits.step case final step? when step > 0) {
      number = limits.min + ((number - limits.min) / step).round() * step;
    }
    if (number < limits.min) number = limits.min;
    if (number > max) number = max;
    return format(number);
  }

  /// A number the way JavaScript prints it, without a trailing `.0`.
  static String format(double number) {
    if (number == number.truncateToDouble() && number.abs() < 1e21) {
      return number.toInt().toString();
    }
    return number.toString();
  }

  /// The number a [type] value stands for, `NaN` when it is not valid:
  /// milliseconds for dates and times, months for `month`.
  static double toNumber(String type, String value) {
    switch (type) {
      case 'number' || 'range':
        if (!_number.hasMatch(value)) return double.nan;
        return double.parse(value);
      case 'date':
        final match = _date.firstMatch(value);
        if (match == null) return double.nan;
        return _day(match.group(1), match.group(2), match.group(3));
      case 'month':
        final match = _month.firstMatch(value);
        if (match == null) return double.nan;
        final year = int.parse(match.group(1) ?? '');
        final month = int.parse(match.group(2) ?? '');
        if (month < 1 || month > 12 || year < 1) return double.nan;
        return ((year - 1970) * 12 + month - 1).toDouble();
      case 'week':
        final match = _week.firstMatch(value);
        if (match == null) return double.nan;
        final year = int.parse(match.group(1) ?? '');
        final week = int.parse(match.group(2) ?? '');
        if (week < 1 || week > _weeksIn(year)) return double.nan;
        return (_weekOneMonday(year) + (week - 1) * _millisPerWeek).toDouble();
      case 'time':
        return _timeOfDay(value);
      case 'datetime-local':
        final split = value.indexOf('T');
        if (split < 0) return double.nan;
        final day = toNumber('date', value.substring(0, split));
        final time = _timeOfDay(value.substring(split + 1));
        return day + time;
    }
    return double.nan;
  }

  static double _day(String? year, String? month, String? day) {
    final y = int.parse(year ?? '');
    final m = int.parse(month ?? '');
    final d = int.parse(day ?? '');
    if (y < 1 || m < 1 || m > 12 || d < 1) return double.nan;
    final date = DateTime.utc(y, m, d);
    if (date.month != m || date.day != d) return double.nan;
    return date.millisecondsSinceEpoch.toDouble();
  }

  static double _timeOfDay(String value) {
    final match = _time.firstMatch(value);
    if (match == null) return double.nan;
    final hours = int.parse(match.group(1) ?? '');
    final minutes = int.parse(match.group(2) ?? '');
    final seconds = int.parse(match.group(3) ?? '0');
    final fraction = (match.group(4) ?? '').padRight(3, '0');
    if (hours > 23 || minutes > 59 || seconds > 59) return double.nan;
    return ((hours * 60 + minutes) * 60 + seconds) * 1000.0 +
        int.parse(fraction);
  }

  static int _weekOneMonday(int year) {
    final january4 = DateTime.utc(year, 1, 4);
    return january4.millisecondsSinceEpoch -
        (january4.weekday - 1) * _millisPerDay;
  }

  static int _weeksIn(int year) {
    final next = _weekOneMonday(year + 1);
    return (next - _weekOneMonday(year)) ~/ _millisPerWeek;
  }

  /// The [type] value for [number], as `valueAsNumber` sets it.
  static String fromNumber(String type, double number) {
    if (number.isNaN || number.isInfinite) return '';
    switch (type) {
      case 'number' || 'range':
        return format(number);
      case 'date':
        final date = DateTime.fromMillisecondsSinceEpoch(
          number.floor(),
          isUtc: true,
        );
        return '${_pad(date.year, 4)}-${_pad(date.month, 2)}-'
            '${_pad(date.day, 2)}';
      case 'month':
        final months = number.floor();
        final year =
            1970 +
            (months ~/ 12) -
            switch (months % 12 < 0) {
              true => 1,
              false => 0,
            };
        final month = months % 12 + 1;
        return '${_pad(year, 4)}-${_pad(month, 2)}';
      case 'week':
        final date = DateTime.fromMillisecondsSinceEpoch(
          number.floor(),
          isUtc: true,
        );
        var year = date.year;
        if (number < _weekOneMonday(year)) year--;
        if (number >= _weekOneMonday(year + 1)) year++;
        final week = (number - _weekOneMonday(year)) ~/ _millisPerWeek + 1;
        return '${_pad(year, 4)}-W${_pad(week, 2)}';
      case 'time':
        return _formatTime(number.floor() % _millisPerDay);
      case 'datetime-local':
        final millis = number.floor();
        final day = millis - millis % _millisPerDay;
        return '${fromNumber('date', day.toDouble())}T'
            '${_formatTime(millis % _millisPerDay)}';
    }
    return '';
  }

  static String _formatTime(int millis) {
    final hours = millis ~/ 3600000;
    final minutes = millis ~/ 60000 % 60;
    final seconds = millis ~/ 1000 % 60;
    final rest = millis % 1000;
    final base = '${_pad(hours, 2)}:${_pad(minutes, 2)}';
    if (seconds == 0 && rest == 0) return base;
    if (rest == 0) return '$base:${_pad(seconds, 2)}';
    return '$base:${_pad(seconds, 2)}.${_pad(rest, 3)}';
  }

  static String _pad(int value, int width) =>
      value.toString().padLeft(width, '0');

  /// What one step of `step="1"` means for [type], in [toNumber] units.
  static double stepScale(String type) => switch (type) {
    'date' => _millisPerDay.toDouble(),
    'week' => _millisPerWeek.toDouble(),
    'time' || 'datetime-local' => 1000,
    _ => 1,
  };

  /// The step a [type] input uses without a `step` attribute.
  static double defaultStep(String type) => switch (type) {
    'time' || 'datetime-local' => 60,
    _ => 1,
  };
}
