import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// What a script that catches the error makes of [source].
String caught(JsHarness js, String source) =>
    '${js.run('''
      try { $source; result = 'no error'; }
      catch (e) { result = e.name + ': ' + e.message; }
    ''')}';

void main() {
  // Every script here sizes its loops to the small limits the test sets, so
  // that a run with no budget still grows by a few megabytes at most.
  late int savedArrayLength;
  setUp(() => savedArrayLength = JsArray.maxLength);
  tearDown(() => JsArray.maxLength = savedArrayLength);

  group('array length', () {
    test('new Array(n) past the limit is an Invalid array length', () {
      JsArray.maxLength = 1000;
      final js = JsHarness();
      expect(caught(js, 'new Array(2000)'), 'RangeError: Invalid array length');
      expect(caught(js, 'Array(1e6)'), 'RangeError: Invalid array length');
      expect(caught(js, 'new Array(500).length'), 'no error');
    });

    test('an index far past the end is no allocation of holes', () {
      JsArray.maxLength = 1000;
      final js = JsHarness();
      expect(
        caught(js, 'var a = []; a[5000] = 1'),
        'RangeError: Invalid array length',
      );
      expect(
        caught(js, 'var b = [1]; b.length = 5000'),
        'RangeError: Invalid array length',
      );
    });
  });

  group('string length', () {
    test('repeat and padding past the limit', () {
      final js = JsHarness()..vm.maxStringLength = 1000;
      expect(
        caught(js, "'x'.repeat(5000)"),
        'RangeError: Invalid string length',
      );
      expect(
        caught(js, "'x'.padStart(5000, 'ab')"),
        'RangeError: Invalid string length',
      );
      expect(caught(js, "'x'.repeat(500).length"), 'no error');
    });

    test('a string that doubles each turn stops at the limit', () {
      final js = JsHarness()..vm.maxStringLength = 1 << 14;
      expect(
        caught(js, "var s = 'xy'; for (var i = 0; i < 20; i++) s = s + s"),
        'RangeError: Invalid string length',
      );
      expect(
        caught(js, "var t = 'xy'; for (var i = 0; i < 20; i++) t += t"),
        'RangeError: Invalid string length',
      );
      expect(
        caught(js, "var a = ['x'.repeat(600), 'y'.repeat(600)]; a.join('--')"),
        'no error',
      );
      expect(
        caught(js, "var a = Array(40).fill('x'.repeat(600)); a.join('')"),
        'RangeError: Invalid string length',
      );
    });
  });

  group('allocation budget', () {
    test('an array that doubles each turn runs out of its units', () {
      final js = JsHarness()..vm.allocationLeft = 5000;
      expect(
        caught(js, 'var a = [1]; for (var i = 0; i < 18; i++) a = a.concat(a)'),
        'RangeError: Out of memory',
      );
    });

    test('the budget stays spent for the rest of the task', () {
      final js = JsHarness()..vm.allocationLeft = 1000;
      expect(
        caught(js, 'Array(600).fill(0).slice()'),
        'RangeError: Out of memory',
      );
      expect(caught(js, 'Array(300)'), 'RangeError: Out of memory');
    });

    test('many small arrays are not counted, fuel bounds them', () {
      final js = JsHarness()..vm.allocationLeft = 1000;
      expect(
        js.show('''
          var total = 0;
          for (var i = 0; i < 2000; i++) total += [1, 2, 3, 4].slice(1).length;
          result = total;
        '''),
        '6000',
      );
    });

    test('ordinary work stays far under the default', () {
      final js = JsHarness();
      expect(
        js.run('''
          var a = [];
          for (var i = 0; i < 100000; i++) a.push({ i: i, s: 'item' + i });
          var b = a.map(x => x.s).filter(s => s.length > 5).slice(10);
          result = b.length + ' ' + b.join(',').length;
        '''),
        '99980 988759',
      );
    });

    test('a typed array of a size no page needs is refused', () {
      final js = JsHarness()..vm.allocationLeft = 5000;
      expect(
        caught(js, 'new Uint8Array(100000)'),
        'RangeError: Out of memory',
      );
      expect(
        caught(js, 'new ArrayBuffer(100000)'),
        'RangeError: Out of memory',
      );
      final other = JsHarness()..vm.allocationLeft = 5000;
      expect(caught(other, 'new Uint8Array(100).length'), 'no error');
    });
  });

  group('per task', () {
    test('every task of a page starts with the whole budget', () {
      final harness = DomHarness('<html><body></body></html>');
      harness.runtime.allocationBudget = 4000;
      for (var task = 0; task < 5; task++) {
        harness.run('var a$task = Array(1500).fill(1);');
      }
      expect(harness.reports, isEmpty);
    });

    test('a task that goes past it is stopped and reported', () {
      final harness = DomHarness('<html><body></body></html>');
      harness.runtime.allocationBudget = 4000;
      harness.run('''
        var a = [];
        for (var i = 0; i < 100; i++) a.push(Array(500).fill(i));
        window.finished = true;
      ''');
      expect(harness.reports.join('\n'), contains('Out of memory'));
      expect(harness.vm.globalObject.lookup('finished'), isNot(true));
    });
  });

  group('DOM nodes per task', () {
    test('a task that adds nodes without end is stopped and reported', () {
      final harness = DomHarness('<html><body></body></html>');
      harness.runtime.nodesPerTask = 100;
      final before = harness.arena.length;
      harness.run('''
        for (var i = 0; i < 1000; i++) {
          document.body.appendChild(document.createElement('div'));
        }
        window.finished = true;
      ''');
      expect(harness.arena.length - before, lessThanOrEqualTo(100));
      expect(harness.reports.join('\n'), contains('DOM nodes'));
      expect(harness.vm.globalObject.lookup('finished'), isNot(true));
    });

    test('the next task has its own allowance', () {
      final harness = DomHarness('<html><body></body></html>');
      harness.runtime.nodesPerTask = 100;
      const script = '''
        for (var i = 0; i < 60; i++) {
          document.body.appendChild(document.createElement('div'));
        }
      ''';
      harness.run(script);
      harness.run(script);
      expect(harness.reports, isEmpty);
      expect(harness.arena.nodeCeiling, DocumentArena.noCeiling);
    });

    test('innerHTML in a loop is counted too', () {
      final harness = DomHarness('<html><body></body></html>');
      harness.runtime.nodesPerTask = 200;
      harness.run('''
        for (var i = 0; i < 1000; i++) document.body.innerHTML += '<p>x</p>';
      ''');
      expect(harness.reports.join('\n'), contains('DOM nodes'));
    });
  });
}
