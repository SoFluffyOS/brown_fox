import 'package:fluffy_js/src/builtins/civil_time.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

void main() {
  test('calendar fields agree with the platform across the date range', () {
    var seed = 7;
    int next() {
      seed =
          (seed * 6364136223846793005 + 1442695040888963407) &
          0x7FFFFFFFFFFFFFFF;
      return seed;
    }

    const limit = 8640000000000000;
    final instants = <int>[
      0, -1, 1, limit, -limit, limit - 1, -limit + 1,
      // Around leap days and century years.
      for (final year in const [1600, 1700, 1900, 2000, 2024, 2100, -1, 0, 1])
        for (final shift in const [
          -86400001,
          -1,
          0,
          1,
          86400000 * 59,
          86400000 * 60,
        ])
          DateTime.utc(year, 3).millisecondsSinceEpoch + shift,
      for (var index = 0; index < 20000; index++) next() % (2 * limit) - limit,
    ];
    var mismatches = 0;
    for (final millis in instants) {
      final expected = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
      final (year, month, day) = CivilTime.date(millis);
      final same =
          year == expected.year &&
          month == expected.month &&
          day == expected.day &&
          CivilTime.weekday(millis) == expected.weekday % 7 &&
          CivilTime.hour(millis) == expected.hour &&
          CivilTime.minute(millis) == expected.minute &&
          CivilTime.second(millis) == expected.second &&
          CivilTime.millisecond(millis) == expected.millisecond;
      if (!same) mismatches++;
    }
    expect(mismatches, 0);
  });

  test('date getters read the same fields the date prints', () {
    expect(
      JsHarness().run(r'''
        var bad = 0;
        for (var t = -62198755200000; t < 4102444800000; t += 86400000 * 37 + 3600000 * 7 + 61001) {
          var d = new Date(t), iso = d.toISOString();
          var parts = [d.getUTCFullYear(), d.getUTCMonth() + 1, d.getUTCDate(), d.getUTCHours(), d.getUTCMinutes(), d.getUTCSeconds(), d.getUTCMilliseconds()];
          var m = /^(-?\+?\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)\.(\d+)Z$/.exec(iso);
          for (var i = 0; i < 7; i++) if (+m[i + 1] !== parts[i]) bad++;
          if (d.getUTCDay() !== (Math.floor(t / 86400000) % 7 + 11) % 7) bad++;
          var local = new Date(t); local.setHours(12);
          if (d.getDay() !== local.getDay() || d.getDate() !== local.getDate()) bad++;
        }
        result = bad;'''),
      0,
    );
  });
}
