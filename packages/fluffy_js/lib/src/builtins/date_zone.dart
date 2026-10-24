/// The offset of the platform's local time zone from UTC, remembered for the
/// UTC day it was asked about. Reading it costs a system call, and every
/// field of a local date asks, so a library that reads a date's year, month,
/// day, hours and minutes would otherwise make five.
final class LocalZoneOffsets {
  static const int _msPerDay = 86400000;
  static const int _slots = 64;
  static const int _unknownDay = -1 << 60;

  /// Marks a day in which the offset changes, which is not remembered.
  static const int _changes = -1 << 60;

  /// Largest instant the platform date type accepts, in milliseconds.
  static const int _limit = 8640000000000000;

  final List<int> _days = List<int>.filled(_slots, _unknownDay);
  final List<int> _offsets = List<int>.filled(_slots, 0);

  static int _ask(int millis) =>
      DateTime.fromMillisecondsSinceEpoch(millis).timeZoneOffset.inMilliseconds;

  /// Milliseconds the local time at [millis] is ahead of UTC.
  int offsetAt(int millis) {
    if (millis.abs() > _limit - 2 * _msPerDay) return _ask(millis);
    final day = (millis - millis % _msPerDay) ~/ _msPerDay;
    final slot = day & (_slots - 1);
    if (_days[slot] == day) {
      final known = _offsets[slot];
      return switch (known == _changes) {
        true => _ask(millis),
        false => known,
      };
    }
    final start = day * _msPerDay;
    final first = _ask(start);
    final last = _ask(start + _msPerDay - 1);
    _days[slot] = day;
    _offsets[slot] = switch (first == last) {
      true => first,
      false => _changes,
    };
    return switch (first == last) {
      true => first,
      false => _ask(millis),
    };
  }

  /// The fields of local time at [millis], as a date in UTC whose fields
  /// read as the wall clock.
  DateTime wallClock(int millis) => DateTime.fromMillisecondsSinceEpoch(
    millis + offsetAt(millis),
    isUtc: true,
  );
}
