import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('normalize', () {
    test('composes and decomposes canonical forms', () {
      expect(
        eval(
          r"result = ['é'.normalize('NFC').length, 'é'.normalize('NFD').length, 'Å'.normalize('NFD').length, 'ạ́'.normalize('NFC').length, 'ạ́'.normalize('NFC').length].join()",
        ),
        "'1,2,2,2,2'",
      );
    });

    test('compatibility forms fold ligatures and width variants', () {
      expect(
        eval(
          "result = ['ﬁ'.normalize('NFKC'), 'ｱ'.normalize('NFKC'), '①'.normalize('NFKD')].join()",
        ),
        "'fi,ア,1'",
      );
    });

    test('Hangul syllables round trip', () {
      expect(
        eval(
          r"const d = '한'.normalize('NFD'); result = [d.length, d.normalize('NFC') === '한'].join()",
        ),
        "'3,true'",
      );
    });

    test('strips accents the common way', () {
      expect(
        eval(
          r"result = 'Crème Brûlée'.normalize('NFD').replace(/[̀-ͯ]/g, '')",
        ),
        "'Creme Brulee'",
      );
    });

    test('an unknown form is a RangeError', () {
      expect(
        eval(
          "try { 'a'.normalize('X') } catch (e) { result = e.name }",
        ),
        "'RangeError'",
      );
    });
  });

  group('case mapping', () {
    test('full mappings and the final sigma', () {
      expect(
        eval(
          r"result = ['ß'.toUpperCase(), 'ﬃ'.toUpperCase(), 'ΑΣ'.toLowerCase(), 'ΑΣ Σ'.toLowerCase(), 'İ'.toLowerCase().length].join()",
        ),
        "'SS,FFI,ας,ας σ,2'",
      );
    });

    test('Turkish locales map dotted and dotless i', () {
      expect(
        eval(
          "result = ['I'.toLocaleLowerCase('tr'), 'i'.toLocaleUpperCase('tr'), 'i'.toLocaleUpperCase('en')].join()",
        ),
        "'ı,İ,I'",
      );
    });
  });

  group('well-formed strings and HTML methods', () {
    test('isWellFormed and toWellFormed', () {
      expect(
        eval(
          r"result = ['ab'.isWellFormed(), '\ud800'.isWellFormed(), '\ud800a'.toWellFormed().charCodeAt(0), '😀'.isWellFormed()].join()",
        ),
        "'true,false,65533,true'",
      );
    });

    test('anchor, big and the trim aliases', () {
      expect(
        eval(
          "result = ['abc'.anchor('x'), 'abc'.big(), 'abc'.link('u\"v'), 'x'.trimLeft === 'x'.trimStart].join()",
        ),
        "'<a name=\"x\">abc</a>,<big>abc</big>,<a href=\"u&quot;v\">abc</a>,true'",
      );
    });
  });

  group('regular expression protocol', () {
    test('strings defer to Symbol.match, replace, search and split', () {
      expect(
        eval('''
          result = [
            'aXbX'.split({ [Symbol.split](s) { return ['custom', s] } }).join('/'),
            'abc'.replace({ [Symbol.replace](s, r) { return s + r } }, '!'),
            'abc'.search({ [Symbol.search](s) { return 7 } }),
            'abc'.match({ [Symbol.match](s) { return 'M' + s } }),
          ].join();
        '''),
        "'custom/aXbX,abc!,7,Mabc'",
      );
    });

    test('matchAll and replaceAll demand the g flag', () {
      expect(
        eval('''
          const names = [];
          try { 'a'.matchAll(/a/) } catch (e) { names.push(e.name) }
          try { 'a'.replaceAll(/a/, '') } catch (e) { names.push(e.name) }
          result = names.join();
        '''),
        "'TypeError,TypeError'",
      );
    });

    test('matchAll returns an iterator', () {
      expect(
        eval(
          "const it = 'a1b2'.matchAll(/\\d/g); result = [typeof it.next, it.next().value[0], [...it].length, Object.prototype.toString.call(it)].join()",
        ),
        "'function,1,1,[object RegExp String Iterator]'",
      );
    });

    test('source escapes slashes and line breaks, flags are sorted', () {
      expect(
        eval(r'''
          result = [new RegExp('/').source, new RegExp('\n').source, /[/]/.source, new RegExp('').source, /./gimsuyd.flags].join('|');
        '''),
        r"'\\/|\\n|[/]|(?:)|dgimsuy'",
      );
    });

    test('the prototype answers its accessors without a receiver', () {
      expect(
        eval(
          "result = [RegExp.prototype.source, RegExp.prototype.flags, String(RegExp.prototype.global), RegExp.prototype.toString.call({ source: 'a', flags: 'g' })].join('|')",
        ),
        "'(?:)||undefined|/a/g'",
      );
    });

    test('invalid flags are a SyntaxError', () {
      expect(
        eval("try { new RegExp('a', 'gg') } catch (e) { result = e.name }"),
        "'SyntaxError'",
      );
    });

    test('legacy RegExp.\$1 reads the last match', () {
      expect(
        eval(
          r"/(x)(y)/.exec('xy'); result = RegExp.$1 + RegExp.$2 + RegExp.lastMatch",
        ),
        "'xyxy'",
      );
    });

    test('the prototype carries the well-known symbol methods', () {
      expect(
        eval('''
          const names = ['match', 'matchAll', 'replace', 'search', 'split'];
          const borrowed = {};
          borrowed[Symbol.replace] = /./[Symbol.replace];
          result = [names.every(n => typeof /./[Symbol[n]] === 'function'), /b/[Symbol.replace]('abc', 'X'), /b/[Symbol.search]('abc'), borrowed[Symbol.replace]('abc', 'X')].join();
        '''),
        "'true,aXc,1,abc'",
      );
    });

    test('RegExp.escape', () {
      expect(eval("result = RegExp.escape('a.b*c')"), r"'\\x61\\.b\\*c'");
    });
  });
}
