import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Runs [source] with every function body left unparsed until first called,
/// and again with every body parsed up front, and checks both agree.
String both(String source, {String? expected}) {
  String run(int threshold) {
    final js = JsHarness();
    js.vm.lazyBodyThreshold = threshold;
    return js.show(source);
  }

  final lazy = run(0);
  final eager = run(1 << 30);
  expect(lazy, eager, reason: 'lazy and eager runs differ');
  if (expected != null) expect(lazy, expected);
  return lazy;
}

void main() {
  group('captured variables', () {
    test('a closure reads and writes its enclosing variables', () {
      both('''
        function counter(start) {
          let n = start;
          function inc() { n += 1; return n; }
          function get() { return n; }
          return { inc, get };
        }
        const c = counter(5);
        c.inc(); c.inc();
        result = c.get();
      ''', expected: '7');
    });

    test('three levels deep reach the outermost variable', () {
      both('''
        function a() {
          var x = 1;
          function b() {
            function c() { x = x + 10; return x; }
            return c();
          }
          return b() + x;
        }
        result = a();
      ''', expected: '22');
    });

    test('a local with the same name hides the outer one', () {
      both('''
        var v = 'outer';
        function f() { var v = 'inner'; return function g() { return v; }(); }
        function h() { return v; }
        result = f() + '/' + h();
      ''', expected: "'inner/outer'");
    });

    test('property names are not variables', () {
      both('''
        function make() {
          var length = 3;
          return function (list) { return list.length + length; };
        }
        result = make()([1, 2]);
      ''', expected: '5');
    });

    test('closures in a loop each see their own binding', () {
      both('''
        const fns = [];
        for (let i = 0; i < 3; i++) { fns.push(function () { return i * 2; }); }
        result = fns.map(f => f()).join();
      ''', expected: "'0,2,4'");
    });

    test('a default parameter value uses an outer variable', () {
      both('''
        var base = 10;
        function f(a, b = base + 1, ...rest) { return a + b + rest.length; }
        result = f(1) + ',' + f(1, 2, 3, 4);
      ''', expected: "'12,5'");
    });

    test('function declarations in nested blocks', () {
      both('''
        function outer() {
          if (true) { function inner() { return 'in'; } }
          return typeof inner === 'function' ? inner() : 'none';
        }
        result = outer();
      ''');
    });
  });

  group('this and arguments', () {
    test('arrow functions take this and arguments from the caller', () {
      both('''
        function Box(v) {
          this.v = v;
          this.get = () => { return this.v + arguments.length; };
          this.nested = () => { return (() => { return this.v; })(); };
        }
        const b = new Box(4);
        result = b.get() + b.nested();
      ''', expected: '9');
    });

    test('a method sees its own this and arguments', () {
      both('''
        const o = {
          n: 3,
          m() { return this.n + arguments.length; },
          get g() { return this.n * 2; },
        };
        result = o.m(1, 2) + o.g;
      ''', expected: '11');
    });

    test('a function reads the call-site this in sloppy code', () {
      both('''
        function f() { return this === globalThis; }
        result = f() + ',' + f.call({});
      ''', expected: "'true,false'");
    });
  });

  group('classes, generators and async functions', () {
    test('constructors, methods, getters, static members and super', () {
      both('''
        class A {
          constructor(x) { this.x = x; }
          get double() { return this.x * 2; }
          static make(x) { return new this(x); }
          hello() { return 'A' + this.x; }
        }
        class B extends A {
          constructor(x) { super(x + 1); }
          hello() { return 'B' + super.hello(); }
        }
        const b = B.make(1);
        result = b.hello() + b.double;
      ''', expected: "'BA24'");
    });

    test('generators resume with their locals', () {
      both('''
        function* take(n) { let i = 0; while (i < n) { yield i * i; i++; } return 'end'; }
        result = [...take(4)].join();
      ''', expected: "'0,1,4,9'");
    });

    test('async functions settle in order', () {
      both('''
        const log = [];
        async function work(name, ms) { await null; log.push(name); return name; }
        async function run() { const a = await work('a'); const b = await work('b'); log.push(a + b); }
        run();
        result = 0;
        Promise.resolve().then(() => Promise.resolve()).then(() => Promise.resolve()).then(() => { globalThis.result = log.join(); });
      ''');
    });
  });

  group('metadata known before the first call', () {
    test('length, name and toString need no compiled body', () {
      both('''
        function add(a, b = 2, c) { return a + b + c; }
        const arrow = (x, y) => { return x + y; };
        class K { m(p, q, ...r) { return 1; } }
        result = [add.length, add.name, arrow.length, arrow.name, K.prototype.m.length,
                  add.toString().length > 20, String(arrow).startsWith('(x, y)')].join();
      ''', expected: "'1,add,2,arrow,2,true,true'");
    });

    test('toString returns the original text', () {
      final text = both('''
        function pad(a) { /* kept */ return a  +  1; }
        result = pad.toString();
      ''');
      expect(text, contains('/* kept */ return a  +  1;'));
    });
  });

  group('string building', () {
    test('a closure appends to an outer string', () {
      both('''
        function build() {
          let out = '';
          const add = (p) => { out += p; };
          for (let i = 0; i < 400; i++) add('ab');
          const grab = () => out;
          return grab().length + ':' + out.length;
        }
        result = build();
      ''', expected: "'800:800'");
    });

    test('self append through a closure', () {
      both('''
        function build() {
          var s = '';
          function add(x) { s = s + x + '-'; }
          for (let i = 0; i < 300; i++) add(i);
          return s.length;
        }
        result = build();
      ''');
    });
  });

  group('errors', () {
    test('a syntax error in an unrun body surfaces as a SyntaxError', () {
      final js = JsHarness();
      js.vm.lazyBodyThreshold = 0;
      expect(
        js.run('''
          function broken() { var = ; }
          result = 'loaded';
        '''),
        'loaded',
      );
      expect(
        js.run('''
          try { broken(); result = 'ran'; } catch (e) { result = e.name; }
        '''),
        'SyntaxError',
      );
    });

    test('a failed first call can be retried', () {
      final js = JsHarness();
      js.vm.lazyBodyThreshold = 0;
      js.run('function broken() { var = ; } result = 1;');
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          js.run(
            'try { broken(); result = 0; } catch (e) { result = e.name; }',
          ),
          'SyntaxError',
        );
      }
    });

    test('line numbers in stack traces match the source', () {
      both('''
        function thrower() {
          return new Error('x').stack;
        }
        result = /line (\\d+)/.exec(thrower())[1];
      ''', expected: "'2'");
    });

    test('a lexical error is reported when the script loads', () {
      final js = JsHarness();
      js.vm.lazyBodyThreshold = 0;
      expect(
        () => js.run("function f() { return 'unterminated; }"),
        throwsA(isA<Object>()),
      );
    });
  });

  group('constructs that need the whole scope', () {
    test('direct eval inside a function sees its variables', () {
      both('''
        function f() { var secret = 42; return function () { return eval('secret + 1'); }(); }
        result = f();
      ''', expected: '43');
    });

    test('with keeps names bound to the object', () {
      both('''
        function f(o) { with (o) { return function () { return a + b; }(); } }
        result = f({ a: 1, b: 2 });
      ''', expected: '3');
    });

    test('a named function expression can call itself', () {
      both('''
        const fact = function me(n) { return n <= 1 ? 1 : n * me(n - 1); };
        result = fact(5);
      ''', expected: '120');
    });
  });

  group('immediately invoked functions', () {
    test('parenthesized and negated forms run as before', () {
      both('''
        var seen = [];
        (function () { seen.push(1); })();
        !function () { seen.push(2); }();
        (() => { seen.push(3); })();
        result = seen.join();
      ''', expected: "'1,2,3'");
    });
  });

  test('a large script runs the same lazy and eager', () {
    final body = StringBuffer('var total = 0;\n');
    for (var index = 0; index < 60; index++) {
      body.write('''
        function f$index(a) {
          var local = a + $index;
          function inner(b) { return local * b + total; }
          total += inner(2) % 7;
          return total;
        }
      ''');
    }
    body.write(
      'for (var i = 0; i < 60; i++) { total += globalThis["f" + i](i); }\n',
    );
    body.write('result = total;');
    both(body.toString());
  });

  group('what the parser skips', () {
    FunctionNode firstFunction(String source, {bool lazy = true}) {
      final program = Parser(source, lazy: lazy).parseProgram();
      return (program.body.first as FunctionDecl).function;
    }

    final longBody = 'return ${List.filled(30, 'value').join(' + ')};';

    test('a large body waits and a small one does not', () {
      expect(
        firstFunction('function big(value) { $longBody }').lazy,
        isNotNull,
      );
      expect(firstFunction('function small() { return 1; }').lazy, isNull);
    });

    test('nothing is skipped unless asked', () {
      final node = firstFunction(
        'function big(value) { $longBody }',
        lazy: false,
      );
      expect(node.lazy, isNull);
      expect(node.body, isNotEmpty);
    });

    test('a body that mentions eval is parsed at once', () {
      final node = firstFunction('function f(a) { $longBody eval(a); }');
      expect(node.lazy, isNull);
    });

    test('a parenthesized function expression is parsed at once', () {
      final program = Parser(
        '(function () { $longBody })(); foo(function () { $longBody });',
        lazy: true,
      ).parseProgram();
      final iife = ((program.body[0] as ExprStmt).expression as Call).callee;
      expect((iife as FunctionExpr).function.lazy, isNull);
      final callback =
          ((program.body[1] as ExprStmt).expression as Call).arguments.single;
      expect((callback as FunctionExpr).function.lazy, isNotNull);
    });

    test('function arguments of a wrapper call are parsed at once', () {
      final program = Parser(
        '(function (root, factory) { $longBody })(this, function () { $longBody });',
        lazy: true,
      ).parseProgram();
      final call = (program.body.first as ExprStmt).expression as Call;
      final factory = call.arguments.last as FunctionExpr;
      expect(factory.function.lazy, isNull);
    });

    test('compiling leaves the body for the first call', () {
      final source = 'function big(value) { $longBody } big(1);';
      final program = Parser(source, lazy: true).parseProgram();
      final template = Compiler(source).compileProgram(program);
      final big = template.functions.single;
      expect(big.isPending, isTrue);
      expect(big.paramCount, 1);
      big.ensureCompiled();
      expect(big.isPending, isFalse);
      expect(big.code, isNotEmpty);
    });
  });

  test('loading a large script is far cheaper when bodies are skipped', () {
    final source = StringBuffer();
    for (var index = 0; index < 3000; index++) {
      source.write(
        'function fn$index(a, b) { var s = 0; for (var i = 0; i < a; i++) '
        '{ s += i * b + $index; if (s > 1e9) { s = s % 7; } } return s; }\n',
      );
    }
    final text = source.toString();
    double best(bool lazy) {
      var fastest = double.infinity;
      final watch = Stopwatch();
      for (var run = 0; run < 4; run++) {
        watch
          ..reset()
          ..start();
        final program = Parser(text, lazy: lazy).parseProgram();
        Compiler(text).compileProgram(program);
        watch.stop();
        final ms = watch.elapsedMicroseconds / 1000;
        if (ms < fastest) fastest = ms;
      }
      return fastest;
    }

    best(true);
    final lazy = best(true);
    final eager = best(false);
    // ignore: avoid_print
    print(
      'load ${text.length ~/ 1024} KiB: lazy ${lazy.toStringAsFixed(1)} ms, '
      'eager ${eager.toStringAsFixed(1)} ms',
    );
    expect(lazy, lessThan(300));
    expect(lazy * 2, lessThan(eager));
  });
}
