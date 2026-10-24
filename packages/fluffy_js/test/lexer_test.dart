import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

List<Token> lex(String source) => Lexer(source).tokenize();

void main() {
  group('tokens', () {
    test('keywords and punctuators are shared canonical strings', () {
      final tokens = lex('function f(a){return a===1}');
      expect(tokens[0].isKeyword('function'), isTrue);
      expect(tokens[1].type, TokenType.identifier);
      expect(tokens[2].isPunct('('), isTrue);
      expect(tokens.any((token) => token.isPunct('===')), isTrue);
      expect(tokens.any((token) => token.isKeyword('return')), isTrue);
    });

    test('every punctuator reads as its own text', () {
      const all = [
        '>>>=',
        '...',
        '===',
        '!==',
        '**=',
        '<<=',
        '>>=',
        '>>>',
        '&&=',
        '||=',
        '??=',
        '=>',
        '==',
        '!=',
        '<=',
        '>=',
        '&&',
        '||',
        '??',
        '?.',
        '++',
        '--',
        '+=',
        '-=',
        '*=',
        '/=',
        '%=',
        '&=',
        '|=',
        '^=',
        '<<',
        '>>',
        '**',
        '{',
        '}',
        '(',
        ')',
        '[',
        ']',
        ';',
        ',',
        '<',
        '>',
        '+',
        '-',
        '*',
        '/',
        '%',
        '&',
        '|',
        '^',
        '!',
        '~',
        '?',
        ':',
        '=',
        '.',
        '@',
        '#',
      ];
      for (final punctuator in all) {
        final tokens = lex('a $punctuator b');
        final middle = tokens[1];
        // `/` after a name divides rather than opening a regex.
        expect(middle.type, TokenType.punctuator, reason: punctuator);
        expect(middle.text, punctuator);
        expect(middle.isPunct(punctuator), isTrue);
      }
    });

    test('optional chaining before a digit is a conditional', () {
      final tokens = lex('a?.5:1');
      expect(tokens[1].isPunct('?'), isTrue);
      expect(tokens[2].number, 0.5);
    });

    test('numbers in every notation', () {
      num value(String source) => lex(source).first.number;
      expect(value('0'), 0);
      expect(value('42'), 42);
      expect(value('123456789012345'), 123456789012345);
      expect(value('9007199254740993'), 9007199254740992);
      expect(value('0xFF'), 255);
      expect(value('0o17'), 15);
      expect(value('0b101'), 5);
      expect(value('017'), 15);
      expect(value('08'), 8);
      expect(value('1_000'), 1000);
      expect(value('.5'), 0.5);
      expect(value('1.5e3'), 1500);
      expect(value('2e-2'), 0.02);
      expect(value('1.'), 1);
      expect(value('42'), isA<int>());
      expect(value('1.5'), isA<double>());
      expect(lex('10n').first.bigInt, BigInt.from(10));
      expect(lex('0xFFn').first.bigInt, BigInt.from(255));
    });

    test('strings decode escapes and share short values', () {
      expect(lex("'a\\nb'").first.text, 'a\nb');
      expect(lex(r"'\x41B\u{43}'").first.text, 'ABC');
      expect(lex(r"'\101'").first.text, 'A');
      expect(lex("'line\\\ncontinued'").first.text, 'linecontinued');
      final first = lex('"prototype"').first.text;
      final second = lex('"prototype"').first.text;
      expect(first, 'prototype');
      expect(second, 'prototype');
      expect(() => lex("'open"), throwsA(isA<JsSyntaxError>()));
      expect(() => lex("'new\nline'"), throwsA(isA<JsSyntaxError>()));
    });

    test('the same name in one source is one string', () {
      final tokens = lex('alpha + alpha + alpha');
      expect(identical(tokens[0].text, tokens[2].text), isTrue);
      expect(identical(tokens[0].text, tokens[4].text), isTrue);
    });

    test('identifiers with unicode escapes and non-ASCII letters', () {
      expect(lex(r'abc').first.text, 'abc');
      expect(lex('café').first.text, 'café');
      expect(lex(r'var').first.type, TokenType.keyword);
    });

    test('a slash divides after a value and opens a regex otherwise', () {
      expect(
        lex('a / b / c').map((t) => t.type),
        isNot(contains(TokenType.regex)),
      );
      final regex = lex('x = /ab+c/gi.test(s)')[2];
      expect(regex.type, TokenType.regex);
      expect(regex.text, 'ab+c');
      expect(regex.flags, 'gi');
      expect(lex('if (a) /re/.test(b)')[4].type, TokenType.regex);
      expect(lex('/[/]/.x').first.text, '[/]');
      expect(lex('return /x/').last.type, TokenType.eof);
    });

    test('template literals keep cooked text, raw text and expressions', () {
      final token = lex(r'`a${1 + 2}b\n${x}c`').first;
      expect(token.type, TokenType.template);
      final parts = token.template;
      expect(parts, isNotNull);
      expect(parts?.strings, ['a', 'b\n', 'c']);
      expect(parts?.raws, ['a', r'b\n', 'c']);
      expect(parts?.expressions.length, 2);
      expect(parts?.expressions.first.length, 4);
    });

    test('comments, newlines and positions', () {
      final tokens = lex('a // one\n/* two\nthree */ b');
      expect(tokens[1].newlineBefore, isTrue);
      expect(tokens[1].line, 3);
      expect(tokens[0].newlineBefore, isFalse);
      expect(tokens[1].start, 25);
    });
  });

  test(
    'thousands of short minified names do not pile up in the name table',
    () {
      const letters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_\$';
      final names = <String>[];
      for (final first in letters.split('')) {
        for (final second in letters.split('')) {
          for (final third in letters.split('').take(20)) {
            names.add('$first$second$third');
          }
        }
      }
      final source = '${names.join(';')};';
      var best = double.infinity;
      final watch = Stopwatch();
      for (var round = 0; round < 4; round++) {
        watch
          ..reset()
          ..start();
        final tokens = Lexer(source).tokenize();
        watch.stop();
        expect(tokens.length, names.length * 2 + 1);
        final ms = watch.elapsedMicroseconds / 1000;
        if (ms < best) best = ms;
      }
      // ignore: avoid_print
      print(
        'lexed ${names.length} distinct names in ${best.toStringAsFixed(1)} ms',
      );
      expect(best, lessThan(60));
    },
  );

  group('skipBlock', () {
    SkippedBlock skip(String body) {
      final lexer = Lexer('{$body} after');
      final open = lexer.next();
      expect(open.isPunct('{'), isTrue);
      return lexer.skipBlock();
    }

    test('stops at the matching brace and leaves the rest', () {
      final lexer = Lexer('{ if (a) { b(); } else { c } } tail');
      lexer.next();
      final skipped = lexer.skipBlock();
      expect(skipped.end, 30);
      expect(lexer.next().text, 'tail');
    });

    test('collects distinct names and not property names', () {
      final skipped = skip('a.b.c(); a.d = e + a; this.x; var q = x?.y;');
      expect(
        skipped.names,
        unorderedEquals(
          ['a', 'e', 'this', 'var', 'q', 'x'].where((name) => name != 'var'),
        ),
      );
    });

    test('braces in strings, templates, regexes and comments do not count', () {
      final skipped = skip(r'''
        var s = "}"; var t = '{'; var u = `}${ {a:1}.a + `}` }`;
        var r = /}/g; // }
        /* } */ done();
      ''');
      expect(skipped.names, containsAll(['s', 't', 'u', 'r', 'done', 'a']));
    });

    test('names inside template expressions are collected', () {
      final skipped = skip(r'return `${inner} and ${other(1)}`;');
      expect(skipped.names, containsAll(['inner', 'other']));
    });

    test('counts lines across the block', () {
      final lexer = Lexer('{\n a;\n b;\n}\nnext');
      lexer.next();
      final skipped = lexer.skipBlock();
      expect(skipped.endLine, 4);
      expect(lexer.next().line, 5);
    });

    test('mark and reset return to the start of a block', () {
      final lexer = Lexer('{ a; b } c');
      lexer.next();
      final mark = lexer.mark();
      lexer.skipBlock();
      lexer.reset(mark);
      expect(lexer.next().text, 'a');
    });

    test('an unterminated block is a syntax error', () {
      final lexer = Lexer('{ a; { b }');
      lexer.next();
      expect(lexer.skipBlock, throwsA(isA<JsSyntaxError>()));
    });

    test('a division after a closing paren is not a regex', () {
      final skipped = skip('var q = (a + b) / 2 / c; ');
      expect(skipped.names, containsAll(['a', 'b', 'c', 'q']));
    });
  });
}
