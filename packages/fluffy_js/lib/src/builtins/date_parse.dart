const List<String> _monthNames = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

/// Offsets in minutes of the zone names `Date.parse` understands.
const Map<String, int> _zoneOffsets = {
  'utc': 0,
  'ut': 0,
  'gmt': 0,
  'z': 0,
  'est': -300,
  'edt': -240,
  'cst': -360,
  'cdt': -300,
  'mst': -420,
  'mdt': -360,
  'pst': -480,
  'pdt': -420,
};

final RegExp _isoDate = RegExp(
  r'^([+-]\d{6}|\d{4})(?:-(\d{2})(?:-(\d{2}))?)?'
  r'(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?)?'
  r'(Z|[+-]\d{2}:?\d{2})?$',
);

/// A calendar reading in the zone its text named, or the local zone.
typedef _Reading = ({
  int year,
  int month,
  int day,
  int hour,
  int minute,
  int second,
  int millisecond,
  int? offsetMinutes,
});

double _timeFrom(_Reading reading) {
  if (reading.year.abs() > 275760) return double.nan;
  final offset = reading.offsetMinutes;
  final hourOverflow = reading.hour == 24;
  final hour = switch (hourOverflow) {
    true => 0,
    false => reading.hour,
  };
  final extraDay = switch (hourOverflow) {
    true => 1,
    false => 0,
  };
  if (offset == null) {
    return DateTime(
      reading.year,
      reading.month,
      reading.day + extraDay,
      hour,
      reading.minute,
      reading.second,
      reading.millisecond,
    ).millisecondsSinceEpoch.toDouble();
  }
  final utc = DateTime.utc(
    reading.year,
    reading.month,
    reading.day + extraDay,
    hour,
    reading.minute,
    reading.second,
    reading.millisecond,
  );
  return (utc.millisecondsSinceEpoch - offset * 60000).toDouble();
}

/// `Date.parse`: the ISO 8601 subset of the specification first, then the
/// informal formats browsers also accept. Returns NaN when nothing fits.
double parseDateText(String text) {
  final trimmed = text.trim();
  final iso = _isoDate.firstMatch(trimmed);
  if (iso != null) return _parseIso(iso);
  return _parseLegacy(trimmed);
}

int _digits(String? text, [int fallback = 0]) =>
    int.tryParse(text ?? '') ?? fallback;

double _parseIso(RegExpMatch match) {
  final yearText = match.group(1) ?? '';
  if (yearText == '-000000') return double.nan;
  final year = int.parse(yearText);
  final month = _digits(match.group(2), 1);
  final day = _digits(match.group(3), 1);
  final hasTime = match.group(4) != null;
  final hour = _digits(match.group(4));
  final minute = _digits(match.group(5));
  final second = _digits(match.group(6));
  final fraction = (match.group(7) ?? '').padRight(3, '0');
  final millisecond = _digits(fraction.substring(0, 3));
  if (month < 1 || month > 12 || day < 1 || day > 31) return double.nan;
  if (hour > 24 || minute > 59 || second > 59) return double.nan;
  final endOfDay =
      hour == 24 && (minute != 0 || second != 0 || millisecond != 0);
  if (endOfDay) return double.nan;
  final zone = match.group(8);
  int? offset;
  if (zone == 'Z') {
    offset = 0;
  } else if (zone != null) {
    offset = _offsetMinutes(zone);
  }
  // A date without a time is UTC, a date with a time and no zone is local.
  if (!hasTime) offset ??= 0;
  return _timeFrom((
    year: year,
    month: month,
    day: day,
    hour: hour,
    minute: minute,
    second: second,
    millisecond: millisecond,
    offsetMinutes: offset,
  ));
}

int _offsetMinutes(String zone) {
  final sign = switch (zone.startsWith('-')) {
    true => -1,
    false => 1,
  };
  final digits = zone.substring(1).replaceAll(':', '');
  if (digits.length <= 2) return sign * _digits(digits) * 60;
  final hours = _digits(digits.substring(0, digits.length - 2));
  final minutes = _digits(digits.substring(digits.length - 2));
  return sign * (hours * 60 + minutes);
}

final RegExp _tokens = RegExp(
  r'\d+(?::\d+)+(?:\.\d+)?|[+-]\d{1,2}:?\d{2}|\d+|[A-Za-z]+|[/\-.,]',
);

double _parseLegacy(String input) {
  final text = input.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  final numbers = <int>[];
  final numberWidths = <int>[];
  int? month;
  int? hour;
  int? minute;
  int? second;
  var millisecond = 0;
  int? offset;
  var pm = false;
  var am = false;
  for (final match in _tokens.allMatches(text)) {
    final token = match.group(0) ?? '';
    final first = token.codeUnitAt(0);
    final isDigit = first >= 0x30 && first <= 0x39;
    if (isDigit && token.contains(':')) {
      final timeParts = token.split(':');
      hour = int.parse(timeParts[0]);
      minute = int.parse(timeParts[1]);
      if (timeParts.length > 2) {
        final secondParts = timeParts[2].split('.');
        second = int.parse(secondParts[0]);
        if (secondParts.length > 1) {
          millisecond = _digits(
            secondParts[1].padRight(3, '0').substring(0, 3),
          );
        }
      }
      continue;
    }
    if (isDigit) {
      numbers.add(int.parse(token));
      numberWidths.add(token.length);
      continue;
    }
    if ((first == 0x2B || first == 0x2D) && token.length > 1) {
      final afterTime = hour != null || offset != null || numbers.length >= 3;
      if (!afterTime && first == 0x2D) {
        numbers.add(int.parse(token.substring(1)));
        numberWidths.add(token.length - 1);
        continue;
      }
      offset = _offsetMinutes(token);
      continue;
    }
    final isLetter = RegExp(r'^[A-Za-z]+$').hasMatch(token);
    if (!isLetter) continue;
    final word = token.toLowerCase();
    if (word == 'am') {
      am = true;
      continue;
    }
    if (word == 'pm') {
      pm = true;
      continue;
    }
    final knownZone = _zoneOffsets[word];
    if (knownZone != null) {
      offset ??= knownZone;
      continue;
    }
    if (word.length >= 3) {
      final index = _monthNames.indexOf(word.substring(0, 3));
      if (index >= 0 && month == null) {
        month = index + 1;
        continue;
      }
    }
    final isDayName = const [
      'sun',
      'mon',
      'tue',
      'wed',
      'thu',
      'fri',
      'sat',
    ].contains(word.length < 3 ? word : word.substring(0, 3));
    if (isDayName) continue;
    return double.nan;
  }
  final composed = _composeDay(month, numbers, numberWidths);
  if (composed == null) return double.nan;
  var year = composed.year;
  final yearIsShort = !_hasWideYear(numbers, numberWidths, year);
  if (yearIsShort && year >= 0 && year < 50) year += 2000;
  if (yearIsShort && year >= 50 && year < 100) year += 1900;
  var hours = hour ?? 0;
  if (pm && hours < 12) hours += 12;
  if (am && hours == 12) hours = 0;
  final day = composed.day;
  final inRange =
      composed.month >= 1 &&
      composed.month <= 12 &&
      day >= 1 &&
      day <= 31 &&
      hours <= 24 &&
      (minute ?? 0) <= 59 &&
      (second ?? 0) <= 59;
  if (!inRange) return double.nan;
  return _timeFrom((
    year: year,
    month: composed.month,
    day: day,
    hour: hours,
    minute: minute ?? 0,
    second: second ?? 0,
    millisecond: millisecond,
    offsetMinutes: offset,
  ));
}

typedef _Day = ({int year, int month, int day});

/// Orders the loose numbers of a date as year, month and day, the way the
/// browsers read them: `1/5/2020`, `2020/1/5`, `Jan 5 2020`, `5 Jan 2020`.
_Day? _composeDay(
  int? month,
  List<int> numbers,
  List<int> widths,
) {
  bool yearFirst() => numbers[0] > 31 || widths[0] >= 3;
  if (month != null) {
    switch (numbers.length) {
      case 1:
        return (year: 2001, month: month, day: numbers[0]);
      case 2:
        final leading = yearFirst();
        return (
          year: switch (leading) {
            true => numbers[0],
            false => numbers[1],
          },
          month: month,
          day: switch (leading) {
            true => numbers[1],
            false => numbers[0],
          },
        );
      default:
        return null;
    }
  }
  switch (numbers.length) {
    case 1:
      if (yearFirst()) return (year: numbers[0], month: 1, day: 1);
      return (year: 2001, month: numbers[0], day: 1);
    case 2:
      return (year: 2001, month: numbers[0], day: numbers[1]);
    case 3:
      if (yearFirst()) {
        return (
          year: numbers[0],
          month: numbers[1],
          day: numbers[2],
        );
      }
      return (
        year: numbers[2],
        month: numbers[0],
        day: numbers[1],
      );
    default:
      return null;
  }
}

bool _hasWideYear(List<int> numbers, List<int> widths, int year) {
  for (var index = 0; index < numbers.length; index++) {
    if (numbers[index] == year && widths[index] >= 3) return true;
  }
  return false;
}
