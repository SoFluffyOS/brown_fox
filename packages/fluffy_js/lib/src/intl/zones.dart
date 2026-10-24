/// When a zone moves its clocks.
enum DaylightRule { none, us, eu, australia, newZealand, egypt }

/// A time zone as a standard offset and a daylight saving rule.
final class Zone {
  const Zone(
    this.id,
    this.standardMinutes, [
    this.rule = DaylightRule.none,
    this.standardName,
    this.daylightName,
    this.standardShort,
    this.daylightShort,
  ]);

  final String id;
  final int standardMinutes;
  final DaylightRule rule;
  final String? standardName;
  final String? daylightName;
  final String? standardShort;
  final String? daylightShort;

  /// Minutes east of UTC at the instant [utcMillis].
  int offsetAt(int utcMillis) => switch (isDaylight(utcMillis)) {
    true => standardMinutes + 60,
    false => standardMinutes,
  };

  bool isDaylight(int utcMillis) {
    if (rule == DaylightRule.none) return false;
    final year = DateTime.fromMillisecondsSinceEpoch(
      utcMillis + standardMinutes * 60000,
      isUtc: true,
    ).year;
    final standard = standardMinutes * 60000;
    switch (rule) {
      case DaylightRule.us:
        final start = _nthSunday(year, 3, 2) + 2 * 3600000 - standard;
        final end = _nthSunday(year, 11, 1) + 2 * 3600000 - standard - 3600000;
        return utcMillis >= start && utcMillis < end;
      case DaylightRule.eu:
        final start = _lastSunday(year, 3) + 3600000;
        final end = _lastSunday(year, 10) + 3600000;
        return utcMillis >= start && utcMillis < end;
      case DaylightRule.australia:
        final end = _nthSunday(year, 4, 1) + 2 * 3600000 - standard;
        final start = _nthSunday(year, 10, 1) + 2 * 3600000 - standard;
        return utcMillis < end || utcMillis >= start;
      case DaylightRule.newZealand:
        final end = _nthSunday(year, 4, 1) + 2 * 3600000 - standard;
        final start = _lastSunday(year, 9) + 2 * 3600000 - standard;
        return utcMillis < end || utcMillis >= start;
      case DaylightRule.egypt:
        // From the last Friday of April to the last Thursday of October,
        // both at the turn of the local day.
        final start = _lastWeekday(year, 4, DateTime.friday) - 2 * 3600000;
        final end =
            _lastWeekday(year, 10, DateTime.thursday) +
            Duration.millisecondsPerDay -
            3 * 3600000;
        return utcMillis >= start && utcMillis < end;
      case DaylightRule.none:
        return false;
    }
  }

  /// Midnight UTC of the last [weekday] of [month].
  static int _lastWeekday(int year, int month, int weekday) {
    final last = DateTime.utc(year, month + 1, 0);
    final back = (last.weekday - weekday) % 7;
    return last.millisecondsSinceEpoch - back * Duration.millisecondsPerDay;
  }

  /// Midnight UTC of the [nth] Sunday of [month].
  static int _nthSunday(int year, int month, int nth) {
    final first = DateTime.utc(year, month);
    final shift = (7 - first.weekday) % 7;
    return first.millisecondsSinceEpoch +
        (shift + (nth - 1) * 7) * Duration.millisecondsPerDay;
  }

  static int _lastSunday(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0);
    final back = last.weekday % 7;
    return last.millisecondsSinceEpoch - back * Duration.millisecondsPerDay;
  }
}

/// The zones `timeZone` understands, found by name in any letter case.
abstract final class Zones {
  static const _us = DaylightRule.us;
  static const _eu = DaylightRule.eu;

  static const utc = Zone('UTC', 0);

  static final Map<String, Zone> _byName = _build();

  static Map<String, Zone> _build() {
    const zones = <Zone>[
      Zone(
        'America/New_York',
        -300,
        _us,
        'Eastern Standard Time',
        'Eastern Daylight Time',
        'EST',
        'EDT',
      ),
      Zone(
        'America/Detroit',
        -300,
        _us,
        'Eastern Standard Time',
        'Eastern Daylight Time',
        'EST',
        'EDT',
      ),
      Zone(
        'America/Toronto',
        -300,
        _us,
        'Eastern Standard Time',
        'Eastern Daylight Time',
        'EST',
        'EDT',
      ),
      Zone(
        'America/Chicago',
        -360,
        _us,
        'Central Standard Time',
        'Central Daylight Time',
        'CST',
        'CDT',
      ),
      Zone(
        'America/Mexico_City',
        -360,
        DaylightRule.none,
        'Central Standard Time',
        'Central Daylight Time',
        'CST',
        'CDT',
      ),
      Zone(
        'America/Denver',
        -420,
        _us,
        'Mountain Standard Time',
        'Mountain Daylight Time',
        'MST',
        'MDT',
      ),
      Zone(
        'America/Phoenix',
        -420,
        DaylightRule.none,
        'Mountain Standard Time',
        'Mountain Daylight Time',
        'MST',
        'MDT',
      ),
      Zone(
        'America/Los_Angeles',
        -480,
        _us,
        'Pacific Standard Time',
        'Pacific Daylight Time',
        'PST',
        'PDT',
      ),
      Zone(
        'America/Vancouver',
        -480,
        _us,
        'Pacific Standard Time',
        'Pacific Daylight Time',
        'PST',
        'PDT',
      ),
      Zone(
        'America/Anchorage',
        -540,
        _us,
        'Alaska Standard Time',
        'Alaska Daylight Time',
        'AKST',
        'AKDT',
      ),
      Zone(
        'Pacific/Honolulu',
        -600,
        DaylightRule.none,
        'Hawaii-Aleutian Standard Time',
        null,
        'HST',
        null,
      ),
      Zone(
        'America/Halifax',
        -240,
        _us,
        'Atlantic Standard Time',
        'Atlantic Daylight Time',
        'AST',
        'ADT',
      ),
      Zone('America/Sao_Paulo', -180),
      Zone('America/Argentina/Buenos_Aires', -180),
      Zone('America/Bogota', -300),
      Zone('America/Lima', -300),
      Zone('America/Santiago', -240),
      Zone('Europe/London', 0, _eu),
      Zone('Europe/Dublin', 0, _eu),
      Zone('Europe/Lisbon', 0, _eu),
      Zone('Atlantic/Reykjavik', 0),
      Zone('Europe/Paris', 60, _eu),
      Zone('Europe/Berlin', 60, _eu),
      Zone('Europe/Madrid', 60, _eu),
      Zone('Europe/Rome', 60, _eu),
      Zone('Europe/Amsterdam', 60, _eu),
      Zone('Europe/Brussels', 60, _eu),
      Zone('Europe/Vienna', 60, _eu),
      Zone('Europe/Zurich', 60, _eu),
      Zone('Europe/Stockholm', 60, _eu),
      Zone('Europe/Oslo', 60, _eu),
      Zone('Europe/Copenhagen', 60, _eu),
      Zone('Europe/Prague', 60, _eu),
      Zone('Europe/Warsaw', 60, _eu),
      Zone('Europe/Budapest', 60, _eu),
      Zone('Africa/Lagos', 60),
      Zone('Europe/Athens', 120, _eu),
      Zone('Europe/Helsinki', 120, _eu),
      Zone('Europe/Kiev', 120, _eu),
      Zone('Europe/Kyiv', 120, _eu),
      Zone('Europe/Bucharest', 120, _eu),
      Zone('Africa/Cairo', 120, DaylightRule.egypt),
      Zone('Africa/Johannesburg', 120),
      Zone('Europe/Istanbul', 180),
      Zone('Europe/Moscow', 180),
      Zone('Africa/Nairobi', 180),
      Zone('Asia/Riyadh', 180),
      Zone('Asia/Tehran', 210),
      Zone('Asia/Dubai', 240),
      Zone('Asia/Karachi', 300),
      Zone('Asia/Kolkata', 330),
      Zone('Asia/Calcutta', 330),
      Zone('Asia/Kathmandu', 345),
      Zone('Asia/Dhaka', 360),
      Zone('Asia/Bangkok', 420),
      Zone('Asia/Ho_Chi_Minh', 420),
      Zone('Asia/Saigon', 420),
      Zone('Asia/Jakarta', 420),
      Zone('Asia/Shanghai', 480),
      Zone('Asia/Hong_Kong', 480),
      Zone('Asia/Singapore', 480),
      Zone('Asia/Taipei', 480),
      Zone('Asia/Manila', 480),
      Zone('Australia/Perth', 480),
      Zone('Asia/Tokyo', 540),
      Zone('Asia/Seoul', 540),
      Zone('Australia/Brisbane', 600),
      Zone('Australia/Sydney', 600, DaylightRule.australia),
      Zone('Australia/Melbourne', 600, DaylightRule.australia),
      Zone('Pacific/Auckland', 720, DaylightRule.newZealand),
    ];
    final map = <String, Zone>{
      'utc': utc,
      'etc/utc': utc,
      'gmt': utc,
      'etc/gmt': utc,
      'z': utc,
    };
    for (final zone in zones) {
      map[zone.id.toLowerCase()] = zone;
    }
    return map;
  }

  static const _longNames = <String, (String, String?)>{
    'Europe/Paris': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Berlin': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Madrid': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Rome': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Amsterdam': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Brussels': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Vienna': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Zurich': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Stockholm': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Oslo': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Copenhagen': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Prague': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Warsaw': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Budapest': (
      'Central European Standard Time',
      'Central European Summer Time',
    ),
    'Europe/Athens': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Europe/Helsinki': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Europe/Kiev': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Europe/Kyiv': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Europe/Bucharest': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Africa/Cairo': (
      'Eastern European Standard Time',
      'Eastern European Summer Time',
    ),
    'Europe/London': ('Greenwich Mean Time', 'British Summer Time'),
    'Europe/Dublin': ('Greenwich Mean Time', 'Irish Standard Time'),
    'Europe/Lisbon': (
      'Western European Standard Time',
      'Western European Summer Time',
    ),
    'Atlantic/Reykjavik': ('Greenwich Mean Time', null),
    'Europe/Moscow': ('Moscow Standard Time', null),
    'Europe/Istanbul': ('GMT+03:00', null),
    'Asia/Kolkata': ('India Standard Time', null),
    'Asia/Calcutta': ('India Standard Time', null),
    'Asia/Tokyo': ('Japan Standard Time', null),
    'Asia/Seoul': ('Korean Standard Time', null),
    'Asia/Shanghai': ('China Standard Time', null),
    'Asia/Hong_Kong': ('Hong Kong Standard Time', null),
    'Asia/Singapore': ('Singapore Standard Time', null),
    'Asia/Taipei': ('Taipei Standard Time', null),
    'Asia/Manila': ('Philippine Standard Time', null),
    'Asia/Bangkok': ('Indochina Time', null),
    'Asia/Ho_Chi_Minh': ('Indochina Time', null),
    'Asia/Saigon': ('Indochina Time', null),
    'Asia/Jakarta': ('Western Indonesia Time', null),
    'Asia/Dubai': ('Gulf Standard Time', null),
    'Asia/Karachi': ('Pakistan Standard Time', null),
    'Asia/Dhaka': ('Bangladesh Standard Time', null),
    'Asia/Riyadh': ('Arabian Standard Time', null),
    'Asia/Tehran': ('Iran Standard Time', null),
    'Asia/Kathmandu': ('Nepal Time', null),
    'Australia/Sydney': (
      'Australian Eastern Standard Time',
      'Australian Eastern Daylight Time',
    ),
    'Australia/Melbourne': (
      'Australian Eastern Standard Time',
      'Australian Eastern Daylight Time',
    ),
    'Australia/Brisbane': ('Australian Eastern Standard Time', null),
    'Australia/Perth': ('Australian Western Standard Time', null),
    'Pacific/Auckland': (
      'New Zealand Standard Time',
      'New Zealand Daylight Time',
    ),
    'Africa/Johannesburg': ('South Africa Standard Time', null),
    'Africa/Nairobi': ('East Africa Time', null),
    'Africa/Lagos': ('West Africa Standard Time', null),
    'America/Sao_Paulo': ('Brasilia Standard Time', null),
    'America/Argentina/Buenos_Aires': ('Argentina Standard Time', null),
    'America/Bogota': ('Colombia Standard Time', null),
    'America/Lima': ('Peru Standard Time', null),
    'America/Santiago': ('Chile Standard Time', null),
  };

  /// The long name of [zone], with daylight saving in effect or not.
  static String? longName(Zone zone, {required bool daylight}) {
    final own = switch (daylight) {
      true => zone.daylightName,
      false => zone.standardName,
    };
    if (own != null) return own;
    final entry = _longNames[zone.id];
    if (entry == null) return null;
    return switch (daylight) {
      true => entry.$2,
      false => entry.$1,
    };
  }

  /// Canonical names of the zones in the table, for `supportedValuesOf`.
  static List<String> get names => [
    for (final zone in _byName.values.toSet())
      if (zone.id.contains('/')) zone.id,
    'UTC',
  ];

  /// The zone called [name], or `null` when it is not known.
  static Zone? find(String name) {
    final lower = name.toLowerCase();
    final known = _byName[lower];
    if (known != null) return known;
    final fixed = RegExp(r'^([+-])(\d{2}):?(\d{2})?$').firstMatch(name);
    if (fixed != null) {
      final sign = fixed.group(1) ?? '+';
      final hours = fixed.group(2) ?? '00';
      final minutes = fixed.group(3) ?? '00';
      final total = int.parse(hours) * 60 + int.parse(minutes);
      final signed = switch (sign) {
        '-' => -total,
        _ => total,
      };
      return Zone('$sign$hours:$minutes', signed);
    }
    return null;
  }
}
