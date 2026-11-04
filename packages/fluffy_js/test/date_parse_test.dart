import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

/// Expectations come from Chrome. Strings that carry their own offset are
/// zone independent; the others are compared with the local constructor.
void main() {
  group('Date.parse', () {
    test('reads the informal formats with an explicit zone', () {
      expect(
        eval('''
          result = [
            'Jan 5, 2020 10:00 UTC',
            'Sun, 05 Jan 2020 10:00:00 GMT',
            'Sun Jan 05 2020 10:00:00 GMT+0100 (Central European Standard Time)',
            '5 Jan 2020 10:20 GMT',
            'Jan 5 2020 10:00 PST',
            '2020-01-05T10:20:30-08:00',
            '2020-01-05T10:20:30.5+05:30',
          ].map(s => Date.parse(s)).join();
        '''),
        "'1578218400000,1578218400000,1578214800000,1578219600000,1578247200000,1578248430000,1578199830500'",
      );
    });

    test('reads slashed and month-name dates as local time', () {
      expect(
        eval('''
          const same = [
            ['2020/01/05', new Date(2020, 0, 5)],
            ['1/5/2020', new Date(2020, 0, 5)],
            ['12/31/99', new Date(1999, 11, 31)],
            ['Jan 5 2020 10:20 PM', new Date(2020, 0, 5, 22, 20)],
            ['March 7 2021 3:04:05 pm', new Date(2021, 2, 7, 15, 4, 5)],
            ['2020-01-05 10:20', new Date(2020, 0, 5, 10, 20)],
            ['2020-01-05T10:20:30', new Date(2020, 0, 5, 10, 20, 30)],
            ['5 January 2020', new Date(2020, 0, 5)],
          ].map(([s, d]) => new Date(s).getTime() === d.getTime());
          result = same.join();
        '''),
        "'true,true,true,true,true,true,true,true'",
      );
    });

    test('date-only ISO forms are UTC', () {
      expect(
        eval(
          "result = [Date.parse('2020'), Date.parse('2020-05'), Date.parse('2020-05-17')].join()",
        ),
        "'1577836800000,1588291200000,1589673600000'",
      );
    });

    test('rejects what is not a date', () {
      expect(
        eval(
          "result = ['2020-13-01', '20200105', '', 'abc', '2020-01-05T25:00:00Z', '1970-01-01T00:00:00,5Z'].map(s => Date.parse(s)).join()",
        ),
        "'NaN,NaN,NaN,NaN,NaN,NaN'",
      );
    });
  });

  group('Date construction', () {
    test('UTC treats years 0 to 99 as 19xx and rejects NaN', () {
      expect(
        eval(
          'result = [new Date(Date.UTC(99, 0)).getUTCFullYear(), Date.UTC(NaN), Date.UTC(2020), Date.UTC(275761, 0)].join()',
        ),
        "'1999,NaN,1577836800000,NaN'",
      );
    });

    test('time values are clipped and truncated', () {
      expect(
        eval(
          'result = [new Date(8.64e15 + 1).getTime(), new Date(1.9).getTime(), new Date(8.64e15).getTime()].join()',
        ),
        "'NaN,1,8640000000000000'",
      );
    });

    test('toISOString writes expanded years', () {
      expect(
        eval(
          'result = [new Date(-62198755200000).toISOString(), new Date(8.64e15).toISOString(), new Date(253402300800000).toISOString()].join()',
        ),
        "'-000001-01-01T00:00:00.000Z,+275760-09-13T00:00:00.000Z,+010000-01-01T00:00:00.000Z'",
      );
    });

    test('setters on an invalid date stay invalid except setFullYear', () {
      expect(
        eval(
          'result = [new Date(NaN).setHours(1), new Date(NaN).setFullYear(2020) > 0, new Date(2020, 5, 15).setMonth(NaN)].join()',
        ),
        "'NaN,true,NaN'",
      );
    });
  });

  group('Date conversion', () {
    test('Symbol.toPrimitive follows the hint', () {
      expect(
        eval(
          "const d = new Date(5); result = [d[Symbol.toPrimitive]('number'), typeof d[Symbol.toPrimitive]('default'), typeof d[Symbol.toPrimitive]('string')].join()",
        ),
        "'5,string,string'",
      );
    });

    test('toString names the zone', () {
      expect(
        eval(
          r'result = /^\w{3} \w{3} \d{2} \d{4} \d{2}:\d{2}:\d{2} GMT[+-]\d{4} \(.+\)$/.test(new Date(0).toString())',
        ),
        'true',
      );
    });

    test('formatting an invalid date does not throw', () {
      expect(
        eval(
          'const d = new Date(NaN); result = [d.toString(), d.toDateString(), d.toTimeString(), d.toUTCString(), d.toJSON()].join()',
        ),
        "'Invalid Date,Invalid Date,Invalid Date,Invalid Date,'",
      );
    });
  });

  test('an invalid date answers NaN from every getter', () {
    expect(
      eval('''
        const d = new Date(NaN);
        const names = Object.getOwnPropertyNames(Date.prototype)
          .filter((n) => /^get/.test(n));
        const strings = ['toLocaleString', 'toLocaleDateString',
          'toLocaleTimeString', 'toString', 'toUTCString'].map((n) => d[n]());
        result = names.filter((n) => !Number.isNaN(d[n]()))
          .concat(strings.filter((s) => s !== 'Invalid Date')).join();
      '''),
      "''",
    );
  });
}
