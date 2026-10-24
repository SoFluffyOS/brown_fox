import 'package:fluffy_js/src/builtins/date_zone.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  test('the remembered offset matches the platform at many instants', () {
    final zone = LocalZoneOffsets();
    var seed = 99;
    int next(int bound) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % bound;
    }

    var mismatches = 0;
    // Around each month boundary of 1990..2040 (where daylight saving
    // changes happen) and at random instants from 1900 to 2100.
    final instants = <int>[
      for (var year = 1990; year <= 2040; year++)
        for (var month = 1; month <= 12; month++)
          for (final shift in const [-3600001, -1, 0, 1, 3600000, 7200000])
            DateTime.utc(year, month, 1).millisecondsSinceEpoch + shift,
      for (var index = 0; index < 4000; index++)
        -2208988800000 + next(1 << 30) * 150 + next(1 << 20),
    ];
    for (final instant in instants) {
      final expected = DateTime.fromMillisecondsSinceEpoch(
        instant,
      ).timeZoneOffset.inMilliseconds;
      if (zone.offsetAt(instant) != expected) mismatches++;
      // A second ask answers from memory and must agree too.
      if (zone.offsetAt(instant) != expected) mismatches++;
    }
    expect(mismatches, 0);
  });

  test('the edges of the date range do not throw', () {
    final zone = LocalZoneOffsets();
    for (final instant in const [
      8640000000000000,
      -8640000000000000,
      8639999999999999,
      0,
      -1,
    ]) {
      expect(() => zone.offsetAt(instant), returnsNormally);
    }
  });

  test('date getters agree with the local time a date prints', () {
    expect(
      run('''
        var bad = 0, total = 0;
        for (var t = Date.UTC(1999, 0, 1); t < Date.UTC(2031, 0, 1); t += 86400000 * 3 + 3600000 * 5 + 123456) {
          var d = new Date(t);
          var m = /^\\w+ (\\w+) (\\d+) (\\d+) (\\d+):(\\d+):(\\d+) GMT/.exec(d.toString());
          total++;
          if (!m || +m[2] !== d.getDate() || +m[3] !== d.getFullYear() || +m[4] !== d.getHours() || +m[5] !== d.getMinutes() || +m[6] !== d.getSeconds()) bad++;
        }
        result = bad + '/' + total;'''),
      startsWith('0/'),
    );
  });
}
