/// Calendar fields of a time value in milliseconds read as UTC, computed with
/// integer arithmetic so reading a field builds no date object.
abstract final class CivilTime {
  static const int _msPerDay = 86400000;

  /// Days since 1970-01-01, rounded down.
  static int days(int millis) => (millis - millis % _msPerDay) ~/ _msPerDay;

  /// 0 for Sunday through 6 for Saturday.
  static int weekday(int millis) => (days(millis) + 4) % 7;

  static int hour(int millis) => millis % _msPerDay ~/ 3600000;

  static int minute(int millis) => millis % 3600000 ~/ 60000;

  static int second(int millis) => millis % 60000 ~/ 1000;

  static int millisecond(int millis) => millis % 1000;

  static int year(int millis) => date(millis).$1;

  /// 1 for January through 12.
  static int month(int millis) => date(millis).$2;

  static int day(int millis) => date(millis).$3;

  /// The proleptic Gregorian year, month (1-12) and day of [millis].
  static (int, int, int) date(int millis) {
    // Days from civil, inverted (H. Hinnant): count in 400-year eras that
    // start on March 1st, so the leap day ends each year.
    final shifted = days(millis) + 719468;
    final era = (shifted - shifted % 146097) ~/ 146097;
    final dayOfEra = shifted - era * 146097;
    final yearOfEra =
        (dayOfEra -
            dayOfEra ~/ 1460 +
            dayOfEra ~/ 36524 -
            dayOfEra ~/ 146096) ~/
        365;
    final dayOfYear =
        dayOfEra - (365 * yearOfEra + yearOfEra ~/ 4 - yearOfEra ~/ 100);
    final shiftedMonth = (5 * dayOfYear + 2) ~/ 153;
    final day = dayOfYear - (153 * shiftedMonth + 2) ~/ 5 + 1;
    final month = switch (shiftedMonth < 10) {
      true => shiftedMonth + 3,
      false => shiftedMonth - 9,
    };
    final year =
        yearOfEra +
        era * 400 +
        switch (month <= 2) {
          true => 1,
          false => 0,
        };
    return (year, month, day);
  }
}
