import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

/// Expected values were read from Chrome's URLPattern.
void main() {
  group('matching', () {
    test('named groups, optional and repeated segments', () {
      expect(
        eval('''
          const t = (p, u) => new URLPattern({ pathname: p }).test(u);
          result = [
            t('/books/:id', 'https://x.com/books/123'),
            t('/books/:id', 'https://x.com/books'),
            t('/books/:id', 'https://x.com/books/1/2'),
            t('/books/:id?', 'https://x.com/books'),
            t('/books/:id*', 'https://x.com/books/a/b'),
            t('/books/:id+', 'https://x.com/books'),
            t('/a/*/c', 'https://x.com/a/b/c'),
            t('/files/:name.:ext', 'https://x.com/files/a.txt'),
            t('/:n(\\\\d+)', 'https://x.com/abc'),
          ].join();
        '''),
        "'true,false,false,true,true,false,true,true,false'",
      );
    });

    test('other components and string patterns', () {
      expect(
        eval('''
          const m = (init, u) => new URLPattern(init).test(u);
          result = [
            m({ hostname: '{*.}?example.com' }, 'https://www.example.com/'),
            m({ hostname: '{*.}?example.com' }, 'https://example.org/'),
            m({ protocol: 'http{s}?' }, 'https://a.com/'),
            m({ protocol: 'http{s}?' }, 'ftp://a.com/'),
            m({ search: 'q=:q' }, 'https://a.com/?q=1'),
            m({ hash: 'sec-:n' }, 'https://a.com/#sec-3'),
            m({ port: '8080' }, 'http://a.com/'),
            m('https://example.com/books/:id', 'https://example.com/books/1?x=1#h'),
            m('https://example.com/books/:id', 'http://example.com/books/1'),
          ].join();
        '''),
        "'true,false,true,false,true,true,false,true,false'",
      );
    });

    test('a base URL fills the leading components', () {
      expect(
        eval('''
          const p = new URLPattern('/books/:id', 'https://example.com');
          result = [p.protocol, p.hostname, p.pathname, p.search, p.test('https://example.com/books/1'), p.test('https://other.com/books/1')].join();
        '''),
        "'https,example.com,/books/:id,*,true,false'",
      );
    });

    test('ignoreCase and the empty pattern', () {
      expect(
        eval('''
          result = [
            new URLPattern({ pathname: '/BOOKS' }).test('https://a.com/books'),
            new URLPattern({ pathname: '/BOOKS' }, { ignoreCase: true }).test('https://a.com/books'),
            new URLPattern().test('https://a.com/anything?x#y'),
          ].join();
        '''),
        "'false,true,true'",
      );
    });
  });

  group('exec and properties', () {
    test('exec reports groups per component', () {
      expect(
        eval('''
          const r = new URLPattern('https://example.com/books/:id').exec('https://example.com/books/123?foo=bar#baz');
          result = [Object.keys(r).join('|'), r.pathname.groups.id, r.pathname.input, r.hash.groups[0], r.inputs.length].join();
        '''),
        "'hash|hostname|inputs|password|pathname|port|protocol|search|username,123,/books/123,baz,1'",
      );
    });

    test('unnamed groups are numbered', () {
      expect(
        eval(
          "const r = new URLPattern({ pathname: '/(\\\\d+)-(\\\\w+)' }).exec('https://example.com/12-ab'); result = [r.pathname.groups[0], r.pathname.groups[1]].join()",
        ),
        "'12,ab'",
      );
    });

    test('a failed match is null and properties echo the pattern', () {
      expect(
        eval('''
          const p = new URLPattern({ pathname: '/a{/b}?' });
          result = [new URLPattern({ pathname: '/x' }).exec('https://a.com/y'), p.pathname, p.hasRegExpGroups, new URLPattern({ pathname: '/:a(\\\\d+)' }).hasRegExpGroups, Object.prototype.toString.call(p)].join('|');
        '''),
        "'|/a{/b}?|false|true|[object URLPattern]'",
      );
    });

    test('a relative pattern string needs a base URL', () {
      expect(
        eval('''
          const names = [];
          try { new URLPattern('relative') } catch (e) { names.push(e.name) }
          try { new URLPattern('/a(') } catch (e) { names.push(e.name) }
          result = names.join();
        '''),
        "'TypeError,TypeError'",
      );
    });
  });
}
