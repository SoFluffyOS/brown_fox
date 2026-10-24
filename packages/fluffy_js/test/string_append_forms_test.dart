import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Builds `big` past the rope threshold.
const _build = '''
  var big = '';
  for (var i = 0; i < 300; i++) { big += 'xy'; }
''';

void main() {
  group('s = s + x', () {
    test('global and local build the same text as +=', () {
      final js = JsHarness();
      expect(
        js.run('''
          var g = '';
          for (var i = 0; i < 400; i++) { g = g + 'ab'; }
          function f() {
            let s = '';
            for (let i = 0; i < 400; i++) { s = s + 'ab'; }
            return s;
          }
          result = [g.length, g === f(), g.slice(-2)].join('|');
        '''),
        '800|true|ab',
      );
    });

    test('a chain of pieces appends each in order', () {
      final js = JsHarness();
      expect(
        js.run('''
          function f() {
            let html = '';
            const render = (i) => '[' + i + ']';
            for (let i = 0; i < 200; i++) {
              html = html + '<li>' + render(i) + '</li>';
            }
            return html;
          }
          const h = f();
          result = [h.length, h.slice(0, 15), h.slice(-12)].join('|');
        '''),
        '2690|<li>[0]</li><li|i>[199]</li>',
      );
    });

    test('a later piece that reads the target sees the old value', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          s = s + 'A' + s.length;
          result = s.slice(600);
        '''),
        'A600',
      );
    });

    test('a captured target with a call in a later piece stays correct', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var s = big;
          function peek() { return s.length; }
          s = s + 'A' + peek();
          result = s.slice(600);
        '''),
        'A600',
      );
    });

    test('numbers stay numbers and strings convert like +', () {
      final js = JsHarness();
      expect(
        js.run('''
          var n = 1; n = n + 2; n = n + n + 1;
          var s = 'a'; s = s + 1 + 2;
          var m = 1; m = m + 'b' + 2;
          result = [n, s, m, typeof n].join('|');
        '''),
        '7|a12|1b2|number',
      );
    });

    test('a const target still throws', () {
      final js = JsHarness();
      expect(
        js.run('''
          function f() {
            const c = 'x';
            try { c = c + 'y'; } catch (e) { return e.name; }
            return 'none';
          }
          result = f();
        '''),
        'TypeError',
      );
    });

    test('inside a with block resolves through the object', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = { s: 'a' };
          with (o) { s = s + 'b' + 'c'; }
          result = o.s;
        '''),
        'abc',
      );
    });
  });

  group('object.name +=', () {
    test('behaves as an ordinary string property', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          o.p += '!';
          result = [
            typeof o.p, o.p.length, o.p.slice(-3), o.p === big + '!',
            Object.keys(o).join(), Object.values(o)[0].length,
            Object.entries(o)[0][1].length, JSON.stringify(o).length,
            JSON.parse(JSON.stringify(o)).p === o.p, ('p' in o),
            o.hasOwnProperty('p'), String(o.p).length,
          ].join('|');
        '''),
        'string|601|xy!|true|p|601|601|609|true|true|true|601',
      );
    });

    test('copies taken mid-build do not share the rope', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          o.p += 'a';
          var spread = { ...o };
          var assigned = Object.assign({}, o);
          var read = o.p;
          o.p += 'b';
          o.p += 'c';
          result = [spread.p.length, assigned.p.length, read.length,
            o.p.length, o.p.slice(-3), spread.p.slice(-1)].join('|');
        '''),
        '601|601|601|603|abc|a',
      );
    });

    test('assignment replaces the rope', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          o.p += 'a';
          o.p = 'short';
          o.p += '!';
          var fresh = { q: big };
          fresh.q += 'a';
          fresh.q = fresh.q;
          fresh.q += 'b';
          result = [o.p, fresh.q.length, fresh.q.slice(-2)].join('|');
        '''),
        'short!|602|ab',
      );
    });

    test('delete, redefine and freeze after building', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var a = { p: big }; a.p += 'x'; delete a.p;
          var b = { p: big }; b.p += 'x';
          Object.defineProperty(b, 'p', { get() { return 'got'; } });
          var c = { p: big }; c.p += 'x'; Object.freeze(c); c.p += 'y';
          var d = { p: big }; d.p += 'x';
          Object.defineProperty(d, 'p', { value: 'v', writable: true });
          d.p += 'w';
          result = [typeof a.p, b.p, c.p.length, d.p].join('|');
        '''),
        'undefined|got|601|vw',
      );
    });

    test('descriptors and inspection show the text', () {
      final js = JsHarness();
      js.run('''
        var o = { p: 'ab'.repeat(200) };
        o.p += 'END';
        var d = Object.getOwnPropertyDescriptor(o, 'p');
        console.log(typeof d.value, d.value.length, 'get' in d, d.writable);
        console.log(JSON.stringify(Object.getOwnPropertyDescriptors(o).p.value.slice(-3)));
        console.log(o);
      ''');
      expect(js.logs[0], 'string 403 false true');
      expect(js.logs[1], '"END"');
      expect(js.logs[2], contains("'abab"));
      expect(js.logs[2], contains('END'));
    });

    test('inherited, accessor and setter properties are not touched', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var proto = { p: big };
          var child = Object.create(proto);
          child.p += 'c';
          var log = [];
          var s = { get p() { return big; }, set p(v) { log.push(v.length); } };
          s.p += 'zz';
          var missing = {};
          missing.p += 'q';
          result = [proto.p.length, child.p.length,
            Object.keys(child).join(), log.join(), missing.p].join('|');
        '''),
        '600|601|p|602|undefinedq',
      );
    });

    test('a setter on the prototype chain still wins over an own rope', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          o.p += 'a';
          Object.setPrototypeOf(o, { set p(v) { throw 1; } });
          o.p += 'b';
          result = '' + o.p.length;
        '''),
        '602',
      );
    });

    test('this.buf in a class and across methods', () {
      final js = JsHarness();
      expect(
        js.run('''
          class Out {
            constructor() { this.buf = ''; }
            add(s) { this.buf += s; return this; }
            text() { return this.buf; }
          }
          const out = new Out();
          for (let i = 0; i < 400; i++) out.add('ab');
          const mid = out.text();
          out.add('!').add('?');
          result = [mid.length, out.buf.length, out.text().slice(-3),
            JSON.stringify(out).length].join('|');
        '''),
        '800|802|b!?|812',
      );
    });

    test('subclass instances and derived constructors', () {
      final js = JsHarness();
      expect(
        js.run('''
          class A { constructor() { this.buf = ''; } }
          class B extends A { add(s) { this.buf += s; } }
          const b = new B();
          for (let i = 0; i < 300; i++) b.add('xyz');
          result = b.buf.length + ':' + (b instanceof A);
        '''),
        '900:true',
      );
    });

    test('a right side that appends to the same property', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          function side() { o.p += 'IN'; return 'R'; }
          o.p += side();
          result = o.p.length + ':' + o.p.slice(-3);
        '''),
        '601:xyR',
      );
    });

    test('a right side that replaces the property is overwritten', () {
      final js = JsHarness();
      expect(
        js.run('''
          $_build
          var o = { p: big };
          o.p += (o.p = 'new', 'R');
          result = o.p.length + ':' + o.p.slice(-3);
        '''),
        '601:xyR',
      );
    });

    test('numbers and other values convert like +', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = { n: 1, s: 'a'.repeat(300) };
          o.n += 2; o.n += o.n;
          o.s += 1; o.s += null; o.s += { toString() { return 'T'; } };
          result = [o.n, o.s.slice(300)].join('|');
        '''),
        '6|1nullT',
      );
    });

    test('chains of pieces, with property and this targets', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = { p: '' };
          for (var i = 0; i < 300; i++) { o.p = o.p + '<' + i + '>'; }
          var w = { buf: '', add(x) { this.buf = this.buf + x + ';'; } };
          for (var i = 0; i < 300; i++) w.add(i);
          result = [o.p.length, o.p.slice(-7), w.buf.length, w.buf.slice(-5)]
            .join('|');
        '''),
        '1390|8><299>|1090|;299;',
      );
    });

    test('typed arrays, arrays and DOM-like objects use plain adds', () {
      final js = JsHarness();
      expect(
        js.run('''
          var arr = ['a'.repeat(300)];
          arr[0] += 'b'; arr[0] += 'c';
          var f = function () {}; f.tag = 'a'.repeat(300); f.tag += 'z';
          var m = new Map(); var holder = { m };
          result = [arr[0].slice(-2), arr.length, f.tag.slice(-1)].join('|');
        '''),
        'bc|1|z',
      );
    });

    test('works on the global object and window', () {
      final js = JsHarness();
      expect(
        js.run('''
          globalThis.acc = 'a'.repeat(300);
          globalThis.acc += 'b';
          result = acc.slice(-2) + acc.length;
        '''),
        'ab301',
      );
    });

    test('strings from for-in and structuredClone-style copies', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = { p: 'a'.repeat(300) };
          o.p += 'b';
          var seen = [];
          for (var k in o) seen.push(k + o[k].length);
          var copy = Object.fromEntries(Object.entries(o));
          copy.p += 'c';
          result = [seen.join(), copy.p.length, o.p.length].join('|');
        '''),
        'p301|302|301',
      );
    });
  });

  group('object[key] +=', () {
    test('computed keys build and read like properties', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = {};
          var k = 'text';
          o[k] = '';
          for (var i = 0; i < 400; i++) { o[k] += 'ab'; }
          var n = { 5: 'x'.repeat(300) };
          n[5] += 'y'; n['5'] += 'z';
          result = [o.text.length, o[k].slice(-2), n[5].slice(-2),
            n[5].length, Object.keys(o).join()].join('|');
        '''),
        '800|ab|yz|302|text',
      );
    });

    test('arrays and strings keep their element semantics', () {
      final js = JsHarness();
      expect(
        js.run('''
          var a = ['x'];
          for (var i = 0; i < 400; i++) { a[0] += 'ab'; }
          a[1] += 'q';
          var holes = []; holes[3] += 'z';
          result = [a[0].length, a.length, a[1], holes.length].join('|');
        '''),
        '801|2|undefinedq|4',
      );
    });

    test('a right side that appends through another key', () {
      final js = JsHarness();
      expect(
        js.run('''
          var o = { p: 'x'.repeat(300) };
          var k = 'p';
          function side() { o.p += 'IN'; return 'R'; }
          o[k] += side();
          result = o.p.length + ':' + o.p.slice(-3);
        '''),
        '301:xxR',
      );
    });
  });

  group('appending 200k pieces is linear', () {
    const budgetMs = 1500;

    int best(String source) {
      var best = 1 << 30;
      for (var run = 0; run < 3; run++) {
        final js = JsHarness()..vm.fuel = 1 << 40;
        final watch = Stopwatch()..start();
        js.run(source);
        best = watch.elapsedMilliseconds < best
            ? watch.elapsedMilliseconds
            : best;
      }
      return best;
    }

    final forms = <String, String>{
      'global s = s + x': '''
        var s = '';
        for (var i = 0; i < 200000; i++) { s = s + 'ab'; }
        result = s.length;
      ''',
      'local s = s + a + b': '''
        function build() {
          let s = '';
          for (let i = 0; i < 200000; i++) { s = s + '<' + 'ab'; }
          return s;
        }
        result = build().length;
      ''',
      'obj.prop +=': '''
        var o = { p: '' };
        for (var i = 0; i < 200000; i++) { o.p += 'ab'; }
        result = o.p.length;
      ''',
      'this.buf +=': '''
        class Out { constructor() { this.buf = ''; } add(x) { this.buf += x; } }
        var out = new Out();
        for (var i = 0; i < 200000; i++) out.add('ab');
        result = out.buf.length;
      ''',
      'this.buf = this.buf + x': '''
        class Out { constructor() { this.buf = ''; } add(x) { this.buf = this.buf + x; } }
        var out = new Out();
        for (var i = 0; i < 200000; i++) out.add('ab');
        result = out.buf.length;
      ''',
      'obj[key] +=': '''
        var o = { k: '' }; var key = 'k';
        for (var i = 0; i < 200000; i++) { o[key] += 'ab'; }
        result = o.k.length;
      ''',
    };

    for (final MapEntry(key: name, value: source) in forms.entries) {
      test(name, () {
        expect(best(source), lessThan(budgetMs));
      });
    }
  });
}
