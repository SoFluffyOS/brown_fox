import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

Program parse(String source) => Parser(source).parseProgram();

void main() {
  group('statements', () {
    test('parses declarations, control flow and functions', () {
      final program = parse('''
        var a = 1, b; let c = [1, 2, 3]; const d = {x: 1, 'y': 2, [k]: 3, z};
        function f(x, y = 2, ...rest) { return x + y; }
        if (a) b = 1; else b = 2;
        for (let i = 0; i < 10; i++) { continue; }
        for (const k in obj) {}
        for (const [i, v] of arr) {}
        while (true) break;
        do { a--; } while (a > 0);
        switch (a) { case 1: b = 1; break; default: b = 2 }
        try { f(); } catch (e) { g(e); } finally { h(); }
        try { f(); } catch { }
        outer: for (;;) { break outer; }
        throw new Error("x");
      ''');
      expect(program.body.length, 15);
    });

    test('automatic semicolon insertion', () {
      final program = parse(
        'var a = 1\nvar b = 2\nfunction f() { return\n1 }\na\n++b',
      );
      expect(program.body.length, 5);
    });

    test('classes with all member kinds', () {
      final program = parse('''
        class A extends B {
          static count = 0;
          #secret = 1;
          name = 'x';
          constructor(a) { super(a); this.a = a; }
          get value() { return this.a; }
          set value(v) { this.a = v; }
          static create() { return new A(1); }
          async load() { await go(); }
          ['computed']() {}
        }
      ''');
      final declaration = program.body.single as ClassDecl;
      expect(declaration.classNode.members.length, 9);
      expect(declaration.classNode.members.first.isStatic, isTrue);
    });
  });

  group('expressions', () {
    test('arrow functions in every form', () {
      expect(
        () => parse(
          'const f = x => x * 2; const g = (a, b) => a + b; const h = () => {}; const i = async x => await x; const j = async (a) => { await a };',
        ),
        returnsNormally,
      );
      expect(
        () => parse(
          'const k = ({a, b}) => a; const l = ([a], ...rest) => a; const m = (a = 1) => a;',
        ),
        returnsNormally,
      );
    });

    test('destructuring in declarations and assignments', () {
      expect(
        () => parse(
          'const {a, b: [c, d = 2], ...e} = obj; [x, y] = [y, x]; ({a, b} = obj);',
        ),
        returnsNormally,
      );
    });

    test('operators and precedence', () {
      final program = parse(
        'a = 1 + 2 * 3 ** 2 ** 2; b = x ?? y || z; c = a ? b : c ? d : e;',
      );
      final first = (program.body.first as ExprStmt).expression as Assign;
      final sum = first.value as Binary;
      expect(sum.operator, '+');
      expect((sum.right as Binary).operator, '*');
    });

    test('optional chaining, spread and templates', () {
      expect(
        () => parse(
          r'a?.b?.[c]?.(d); f(...args, 1); [...a, ...b]; ({...o, x: 1}); `a${b}c${`n${d}`}`; tag`x${1}`;',
        ),
        returnsNormally,
      );
    });

    test('regex literals versus division', () {
      final program = parse('a = b / c / d; e = /re+/gi.test(x); f = (a) / 2;');
      expect(program.body.length, 3);
      final regexAssign = (program.body[1] as ExprStmt).expression as Assign;
      expect(
        ((regexAssign.value as Call).callee as Member).object,
        isA<RegexLit>(),
      );
    });

    test('new, typeof, delete, void, in and instanceof', () {
      expect(
        () => parse(
          'new A; new A(1); new a.b.C(); typeof x; delete o.p; void 0; "a" in o; x instanceof Y; new (f())();',
        ),
        returnsNormally,
      );
    });

    test('getters, setters, methods and shorthand in objects', () {
      expect(
        () => parse(
          'o = { get a() { return 1 }, set a(v) {}, m() {}, async n() {}, "s": 1, 2: 3, get: 1, set: 2, async: 3 };',
        ),
        returnsNormally,
      );
    });

    test('in operator is disabled inside for initializers only', () {
      expect(
        () => parse('for (var i = "a" in o ? 1 : 2; i < 3; i++) {}'),
        throwsA(isA<JsSyntaxError>()),
      );
      expect(() => parse('x = ("a" in o);'), returnsNormally);
    });
  });

  group('errors', () {
    test('reports syntax errors with lines', () {
      expect(() => parse('var = 1;'), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('\n\nfunction ('), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('a +'), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('{'), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('1 = 2'), throwsA(isA<JsSyntaxError>()));
      try {
        parse('a\n\n}');
      } on JsSyntaxError catch (error) {
        expect(error.line, 3);
      }
    });

    test('lexer errors', () {
      expect(() => parse('"unterminated'), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('`unterminated'), throwsA(isA<JsSyntaxError>()));
      expect(() => parse('a ¤ b'), throwsA(isA<JsSyntaxError>()));
    });
  });

  group('lexer', () {
    test('numbers', () {
      final tokens = Lexer(
        '1 2.5 .5 0xff 0b101 0o17 1e3 1_000 10n 0xFFn',
      ).tokenize();
      final values = [
        for (final token in tokens.where((t) => t.type == TokenType.number))
          token.number,
      ];
      expect(values, [1, 2.5, 0.5, 255, 5, 15, 1000, 1000]);
      final bigs = [
        for (final token in tokens.where((t) => t.type == TokenType.bigint))
          token.bigInt,
      ];
      expect(bigs, [BigInt.from(10), BigInt.from(255)]);
    });

    test('string escapes', () {
      final tokens = Lexer(r'"a\nb\t\x41B\u{1F600}\\"').tokenize();
      expect(tokens.first.text, 'a\nb\tAB\u{1F600}\\');
    });
  });
}
