import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// A page whose tasks stop at every look at the clock, so each long run is
/// cut into many slices.
DomHarness slicedPage(String html, {Map<String, String> scripts = const {}}) {
  final dom = DomHarness(html, scripts: scripts);
  dom.runtime
    ..runsTasksBetweenFrames = true
    ..taskSlice = Duration.zero;
  return dom;
}

/// Lets the event loop carry on with stopped tasks until the page has
/// stayed idle for a while; the number of turns it took.
Future<int> settle(DomHarness dom) async {
  var turns = 0;
  var idle = 0;
  while (turns < 20000 && idle < 20) {
    final waiting = dom.runtime.isBusy || dom.runtime.hasWaitingTasks;
    idle = switch (waiting) {
      true => 0,
      false => idle + 1,
    };
    await Future<void>.delayed(Duration.zero);
    turns++;
  }
  return turns;
}

/// What [expression] gives now, read past the gate, as no page script
/// could while a task is stopped.
String peek(DomHarness dom, String expression) =>
    dom.vm.inspect(dom.vm.evalSource(expression), top: false);

String read(DomHarness dom, String expression) {
  dom.runtime.taskSlice = null;
  final shown = dom.show('result = $expression;');
  dom.runtime.taskSlice = Duration.zero;
  return shown;
}

/// Code that exercises loops, calls, recursion, closures, exceptions and
/// generators, ending in one value that depends on all of them.
const String workload = '''
  function fib(n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
  function work() {
    let total = 0;
    for (let i = 0; i < 20000; i++) {
      total = (total + i * 7) % 1000003;
      try {
        if (i % 500 === 0) throw new Error('at ' + i);
      } catch (error) {
        total += error.message.length;
      } finally {
        total += 1;
      }
    }
    const adders = [];
    for (let i = 0; i < 50; i++) adders.push((x) => x + i);
    for (const add of adders) total = add(total);
    function* count(limit) { for (let i = 0; i < limit; i++) yield i; }
    for (const value of count(200)) total += value;
    let words = '';
    for (let i = 0; i < 300; i++) words += String.fromCharCode(97 + i % 26);
    total += words.length + fib(18);
    const list = [];
    for (let i = 0; i < 2000; i++) list.push(i % 13);
    total += list.map((x) => x * 2).filter((x) => x > 5).reduce((a, b) => a + b, 0);
    return total;
  }
''';

void main() {
  group('a run stopped by its time slice', () {
    test('carries on to the same result as a run in one go', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript(workload);
      final work = vm.globalObject.lookup('work');
      final whole = vm.callFunction(work, undefined, const []);
      Object? sliced;
      vm.sliceEnd = 0;
      vm.callThen(work, undefined, const [], (result) => sliced = result);
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(resumes, greaterThan(10));
      expect(sliced, whole);
      expect(vm.mainFiber.depth, 0);
      expect(vm.mainFiber.sp, 0);
    });

    test('a getter, a bound function and a spread call run in frames that '
        'the slice can stop', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        function spin(limit) {
          let n = 0;
          for (let i = 0; i < limit; i++) n += i;
          return n;
        }
        const holder = { get total() { return spin(20000); } };
        const bound = spin.bind(null);
        function all() {
          return [holder.total, bound(20000), spin(...[20000])].join();
        }
      ''');
      Object? got;
      vm.sliceEnd = 0;
      final before = vm.suspensions;
      vm.callThen(
        vm.globalObject.lookup('all'),
        undefined,
        const [],
        (result) => got = result,
      );
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(vm.suspensions - before, greaterThan(20));
      expect(got, '199990000,199990000,199990000');
    });

    test('calls of functions compiled on their first call make progress '
        'and finish', () {
      final vm = Interpreter()..installBuiltins();
      final padding = List.filled(
        40,
        'total = (total * 31 + 7) % 1000003;',
      ).join(' ');
      final functions = [
        for (var index = 0; index < 30; index++)
          'function f$index(total) { $padding return total + $index; }',
      ].join('\n');
      vm.runScript('''
        $functions
        function all() {
          let total = 1;
          for (let i = 0; i < 30; i++) total = globalThis['f' + i](total);
          return total;
        }
      ''');
      final whole = Interpreter()..installBuiltins();
      whole.runScript(
        '$functions result = (function () { let total = 1; '
        "for (let i = 0; i < 30; i++) total = globalThis['f' + i](total); "
        'return total; })();',
      );
      Object? got;
      vm.sliceEnd = 0;
      vm.callThen(
        vm.globalObject.lookup('all'),
        undefined,
        const [],
        (result) => got = result,
      );
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(resumes, lessThan(100000));
      expect(got, whole.globalObject.lookup('result'));
    });

    test('a loop whose turns each take long stops near the end of its '
        'slice', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        const big = [];
        for (let i = 0; i < 20000; i++) big.push(i);
        var turns = 0;
        function heavy() {
          for (let i = 0; i < 1500; i++) {
            big.indexOf(-1);
            turns++;
          }
          return turns;
        }
      ''');
      Object? got;
      vm.sliceEnd = Interpreter.sliceClock.elapsedMicroseconds + 2000;
      vm.callThen(
        vm.globalObject.lookup('heavy'),
        undefined,
        const [],
        (result) => got = result,
      );
      // Each turn of the loop is one backward jump of fuel but a long
      // built-in call: the clock is looked at by time, not by fuel alone.
      expect(vm.isSuspended, isTrue);
      expect(vm.globalObject.lookup('turns'), lessThan(1000));
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.sliceEnd = Interpreter.sliceClock.elapsedMicroseconds + 2000;
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(got, 1500);
    });

    test('a forEach whose callback only calls built-ins stops near the end '
        'of its slice', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        const big = [];
        for (let i = 0; i < 20000; i++) big.push(i);
        const items = [];
        for (let i = 0; i < 1500; i++) items.push(-i - 1);
        var turns = 0;
        function heavy() {
          items.forEach((item) => { big.indexOf(item); turns++; });
          return turns;
        }
      ''');
      Object? got;
      vm.sliceEnd = Interpreter.sliceClock.elapsedMicroseconds + 2000;
      vm.callThen(
        vm.globalObject.lookup('heavy'),
        undefined,
        const [],
        (result) => got = result,
      );
      expect(vm.isSuspended, isTrue);
      expect(vm.globalObject.lookup('turns'), lessThan(1000));
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.sliceEnd = Interpreter.sliceClock.elapsedMicroseconds + 2000;
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(got, 1500);
    });

    test('a bound function is sliced as its target is, with its bound '
        'receiver and arguments', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        function spin(base, limit) {
          let n = this.start;
          for (let i = 0; i < limit; i++) n += i;
          return base + n;
        }
        var bound = spin.bind({ start: 1 }, 10).bind(null);
      ''');
      Object? got;
      vm.sliceEnd = 0;
      final before = vm.suspensions;
      vm.callThen(
        vm.globalObject.lookup('bound'),
        undefined,
        const [20000],
        (result) => got = result,
      );
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(vm.suspensions - before, greaterThan(5));
      expect(got, 199990011);
    });

    test('Array.from runs its mapper where the slice can stop it, with an '
        'item and its index', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        function spin(limit) {
          let n = 0;
          for (let i = 0; i < limit; i++) n += i;
          return n;
        }
        function all() {
          const counted = Array.from({ length: 4 }, function (_, i) {
            return spin(20000) + i + this.add + arguments.length;
          }, { add: 100 });
          const letters = Array.from('abc', (letter, i) => letter + i);
          return counted.join() + ' ' + letters.join();
        }
      ''');
      Object? got;
      vm.sliceEnd = 0;
      final before = vm.suspensions;
      vm.callThen(
        vm.globalObject.lookup('all'),
        undefined,
        const [],
        (result) => got = result,
      );
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(vm.suspensions - before, greaterThan(5));
      expect(
        got,
        '199990102,199990103,199990104,199990105 a0,b1,c2',
      );
    });

    test('a throw after a resume goes to its handler', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        function late() {
          let n = 0;
          for (let i = 0; i < 20000; i++) n += i;
          throw new TypeError('late ' + n);
        }
      ''');
      Object? caught;
      vm.sliceEnd = 0;
      vm.callThen(
        vm.globalObject.lookup('late'),
        undefined,
        const [],
        (_) => fail('it returned'),
        onError: (error) => caught = error,
      );
      expect(vm.isSuspended, isTrue);
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(vm.inspect(caught, top: false), contains('late 199990000'));
    });

    test('a run under a Dart callback is not stopped', () {
      final vm = Interpreter()..installBuiltins();
      vm.runScript('''
        function outer() {
          return [1, 2, 3].sort((a, b) => {
            let n = 0;
            for (let i = 0; i < 5000; i++) n += i;
            return b - a + n * 0;
          }).join();
        }
      ''');
      Object? got;
      vm.sliceEnd = 0;
      vm.callThen(
        vm.globalObject.lookup('outer'),
        undefined,
        const [],
        (result) => got = result,
      );
      var resumes = 0;
      while (vm.isSuspended && resumes < 100000) {
        vm.resumeSuspended();
        resumes++;
      }
      vm.sliceEnd = -1;
      expect(got, '3,2,1');
    });
  });

  group('a page task stopped by its slice', () {
    test('yields to the event loop and resumes with the same result', () async {
      final dom = slicedPage('<p></p>');
      dom.runtime.runScript('$workload; var result = work();');
      expect(dom.runtime.isBusy, isTrue);
      final turns = await settle(dom);
      expect(turns, greaterThan(5));
      final vm = Interpreter()..installBuiltins();
      vm.runScript(workload);
      final whole = vm.callFunction(
        vm.globalObject.lookup('work'),
        undefined,
        const [],
      );
      expect(read(dom, 'result'), '$whole');
    });

    test('runs to completion before its microtasks and later tasks', () async {
      final dom = slicedPage('<p id="p"></p>');
      dom.run('''
        var log = [];
        document.getElementById('p').addEventListener('click', () => {
          log.push('click');
        });
      ''');
      dom.runtime.runScript('''
        log.push('start');
        Promise.resolve().then(() => log.push('micro'));
        setTimeout(() => log.push('timer'), 0);
        let n = 0;
        for (let i = 0; i < 30000; i++) n += i;
        log.push('end');
      ''');
      expect(dom.runtime.isBusy, isTrue);
      // Input that arrives meanwhile waits for the task.
      dom.dispatch('click', dom.byId('p'));
      expect(peek(dom, 'log.join()'), "'start'");
      await settle(dom);
      expect(read(dom, 'log.join()'), "'start,end,micro,click,timer'");
    });

    test(
      'a task runs on past its slice while nothing waits for the turn',
      () async {
        final dom = slicedPage('<p></p>');
        var wanted = false;
        dom.runtime
          ..turnWanted = (() => wanted)
          ..longTaskSlice = const Duration(seconds: 30);
        const spin = '''
        var n = 0;
        for (let i = 0; i < 3000; i++) n += i;
      ''';
        dom.runtime.runScript(spin);
        expect(dom.runtime.isBusy, isFalse);
        wanted = true;
        dom.runtime.runScript(spin);
        expect(dom.runtime.isBusy, isTrue);
        await settle(dom);
        expect(read(dom, 'n'), '4498500');
      },
    );

    test('a timer the stopped task clears does not fire', () async {
      final dom = slicedPage('<p></p>');
      dom.run('''
        var log = [];
        var later;
        setTimeout(() => {
          let n = 0;
          for (let i = 0; i < 30000; i++) n += i;
          clearTimeout(later);
          log.push('first');
        }, 0);
        later = setTimeout(() => log.push('second'), 0);
      ''');
      dom.advance(1);
      await settle(dom);
      dom.advance(1);
      await settle(dom);
      expect(read(dom, 'log.join()'), "'first'");
    });

    test('an async function sliced after its await keeps its order', () async {
      final dom = slicedPage('<p></p>');
      dom.runtime.runScript('''
        var log = [];
        async function load() {
          log.push('before');
          await null;
          let n = 0;
          for (let i = 0; i < 30000; i++) n += i;
          log.push('after ' + n);
          return n;
        }
        load().then((n) => log.push('then ' + (n > 0)));
        Promise.resolve().then(() => log.push('second'));
      ''');
      await settle(dom);
      expect(
        read(dom, 'log.join()'),
        "'before,after 449985000,second,then true'",
      );
    });

    test('an async function called by a sliced run is sliced before its '
        'first await, and its caller gets the promise', () async {
      final dom = slicedPage('<p></p>');
      dom.runtime.runScript('''
        var log = [];
        async function prepare(limit) {
          let n = 0;
          for (let i = 0; i < limit; i++) n += i;
          log.push('body ' + n);
          if (limit < 0) throw new Error('never');
          await null;
          log.push('resumed');
          return n;
        }
        async function fails() {
          let n = 0;
          for (let i = 0; i < 20000; i++) n += i;
          throw new Error('failed ' + n);
        }
        const first = prepare(30000);
        log.push('caller ' + (first instanceof Promise));
        first.then((n) => log.push('then ' + n));
        fails().catch((error) => log.push(error.message));
        log.push('end');
      ''');
      expect(dom.runtime.isBusy, isTrue);
      final stops = dom.vm.suspensions;
      await settle(dom);
      expect(dom.vm.suspensions - stops, greaterThan(5));
      expect(
        read(dom, 'log.join()'),
        "'body 449985000,caller true,end,resumed,failed 199990000,"
        "then 449985000'",
      );
    });

    test('a message listener is sliced, and the next listener and later '
        'messages wait for it', () async {
      final dom = slicedPage('<p></p>');
      dom.runtime.runScript('''
        var log = [];
        const channel = new MessageChannel();
        channel.port1.onmessage = (event) => {
          let n = 0;
          for (let i = 0; i < 30000; i++) n += i;
          log.push('first ' + event.data + ' ' + n);
          Promise.resolve().then(() => log.push('micro ' + event.data));
        };
        channel.port1.addEventListener('message', (event) => {
          log.push('second ' + event.data + ' ' +
            (event.currentTarget === channel.port1));
        });
        channel.port2.postMessage('a');
        channel.port2.postMessage('b');
      ''');
      final stops = dom.vm.suspensions;
      await settle(dom);
      expect(dom.vm.suspensions - stops, greaterThan(5));
      expect(
        read(dom, 'log.join()'),
        "'first a 449985000,second a true,micro a,"
        "first b 449985000,second b true,micro b'",
      );
    });

    test('DOMContentLoaded and load listeners are sliced, keep their order, '
        'and see the document as it was when their event fired', () async {
      final dom = slicedPage('''
        <script>
          var log = [];
          function spin() { let n = 0; for (let i = 0; i < 30000; i++) n += i; return n; }
          document.addEventListener('readystatechange', () => {
            log.push('state ' + document.readyState);
          });
          document.addEventListener('DOMContentLoaded', () => {
            log.push('dcl ' + spin() + ' ' + document.readyState);
            Promise.resolve().then(() => log.push('micro dcl'));
          });
          window.addEventListener('DOMContentLoaded', () => log.push('dcl window'));
          window.addEventListener('load', () => log.push('load ' + spin()));
          window.addEventListener('load', () => log.push('load second'));
          window.addEventListener('pageshow', () => log.push('pageshow'));
        </script>
      ''');
      dom.load();
      final stops = dom.vm.suspensions;
      await settle(dom);
      expect(dom.vm.suspensions - stops, greaterThan(5));
      expect(
        read(dom, 'log.join()'),
        "'state interactive,dcl 449985000 interactive,micro dcl,dcl window,"
        "state complete,load 449985000,load second,pageshow'",
      );
    });

    test('turns between two frames share one slice while the view moves, '
        'and a task past its share carries on after the next frame', () async {
      final dom = DomHarness('<p></p>');
      dom.runtime
        ..runsTasksBetweenFrames = true
        ..taskSlice = const Duration(milliseconds: 2)
        ..frameShare = const Duration(milliseconds: 2)
        ..turnWanted = (() => true);
      dom.runtime.runScript(
        'var n = 0; for (let i = 0; i < 300000; i++) n += i % 7;',
      );
      expect(dom.runtime.isBusy, isTrue);
      final stops = dom.vm.suspensions;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      // No frame came: the task waits for one.
      expect(dom.vm.suspensions, stops);
      dom.advance(16);
      await Future<void>.delayed(Duration.zero);
      expect(dom.vm.suspensions, greaterThan(stops));
      // Without frames it still carries on, a turn every little while.
      for (var turn = 0; turn < 2000 && dom.runtime.isBusy; turn++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(dom.runtime.isBusy, isFalse);
      expect(read(dom, 'n'), '899997');
    });

    test('after a frame the turns run on until shortly before the next one '
        'is due, past their share', () async {
      final dom = DomHarness('<p></p>');
      dom.runtime
        ..runsTasksBetweenFrames = true
        ..taskSlice = const Duration(milliseconds: 1)
        ..frameShare = const Duration(milliseconds: 1)
        ..turnWanted = (() => true);
      dom.runtime.runScript(
        'var n = 0; for (let i = 0; i < 3000000; i++) n += i % 7;',
      );
      expect(dom.runtime.isBusy, isTrue);
      dom.advance(16);
      final stops = dom.vm.suspensions;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // A share alone would have stopped after one turn until a frame.
      expect(dom.vm.suspensions - stops, greaterThan(2));
      for (var turn = 0; turn < 4000 && dom.runtime.isBusy; turn++) {
        dom.advance(16);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(dom.runtime.isBusy, isFalse);
    });

    test('modules run after their dependencies, each to its end', () async {
      final dom = slicedPage(
        '<script type="module" src="main.js"></script>',
        scripts: {
          'dep.js': '''
            export const log = [];
            let n = 0;
            for (let i = 0; i < 30000; i++) n += i;
            log.push('dep ' + n);
          ''',
          'main.js': '''
            import { log } from './dep.js';
            log.push('main');
            window.result = log;
            document.addEventListener('DOMContentLoaded', () => {
              log.push('loaded');
            });
          ''',
        },
      );
      dom.load();
      await settle(dom);
      expect(read(dom, 'result.join()'), "'dep 449985000,main,loaded'");
    });

    test('the next script waits for a stopped one', () async {
      final dom = slicedPage('''
        <script>
          var log = [];
          let n = 0;
          for (let i = 0; i < 30000; i++) n += i;
          log.push('first ' + document.currentScript.id);
        </script>
        <script id="second">log.push('second ' + document.currentScript.id);</script>
      ''');
      dom.load();
      await settle(dom);
      expect(read(dom, 'log.join()'), "'first ,second second'");
    });

    test('a task over its budget is still stopped', () async {
      final arena = DocumentArena(AtomTable());
      final parsed = HtmlParser(arena).parse(const StringSourceText('<p></p>'));
      final reports = <String>[];
      final runtime =
          ScriptRuntime(
              arena: arena,
              environment: HeadlessEnvironment(),
              scriptBudget: 50000,
              callbackBudget: 50000,
            )
            ..onReport = ((message, {required isError}) => reports.add(message))
            ..runsTasksBetweenFrames = true
            ..taskSlice = Duration.zero;
      runtime.runDocument(parsed);
      runtime.runScript('var spins = 0; while (spins < 1e9) spins++;');
      var turns = 0;
      while (runtime.isBusy && turns < 20000) {
        await Future<void>.delayed(Duration.zero);
        turns++;
      }
      expect(runtime.isBusy, isFalse);
      expect(reports.join(), contains('ran too long'));
    });
  });
}
