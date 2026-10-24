import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html></html>'}) =>
    DomHarness(html).show(source);

void main() {
  group('array methods on array-likes', () {
    test('push writes through the receiver', () {
      expect(
        eval('''
          const o = { length: 0 };
          Array.prototype.push.call(o, 'a', 'b');
          Array.prototype.push.apply(o, ['c']);
          result = [o.length, o[0], o[2]].join();
        '''),
        "'3,a,c'",
      );
    });

    test('pop, shift and unshift keep the receiver in step', () {
      expect(
        eval('''
          const o = { length: 3, 0: 'x', 1: 'y', 2: 'z' };
          const last = Array.prototype.pop.call(o);
          const first = Array.prototype.shift.call(o);
          Array.prototype.unshift.call(o, 'w');
          result = [last, first, o.length, o[0], o[1]].join();
        '''),
        "'z,x,2,w,y'",
      );
    });

    test('a NodeList can be appended to a jQuery-style collection', () {
      expect(
        eval(
          '''
          const bag = { length: 0 };
          Array.prototype.push.apply(bag, document.querySelectorAll('li'));
          result = [bag.length, bag[1].textContent].join();
        ''',
          html: '<html><body><ul><li>a</li><li>b</li></ul></body></html>',
        ),
        "'2,b'",
      );
    });
  });

  group('template contents', () {
    const page =
        '<html><body><template id="t"><li>a</li><li>b</li></template></body></html>';

    test('parsed children are not children of the template', () {
      expect(
        eval('''
          const t = document.getElementById('t');
          result = [
            t.childNodes.length,
            String(t.firstElementChild),
            t.content.childNodes.length,
            document.querySelectorAll('li').length,
          ].join();
        ''', html: page),
        "'0,null,2,0'",
      );
    });

    test('markup still serializes with the contents', () {
      expect(
        eval(
          "result = document.getElementById('t').outerHTML",
          html: page,
        ),
        "'<template id=\"t\"><li>a</li><li>b</li></template>'",
      );
    });

    test('cloning a template clones its contents', () {
      expect(
        eval('''
          const copy = document.getElementById('t').cloneNode(true);
          result = [copy.content.childNodes.length, copy.childNodes.length]
            .join();
        ''', html: page),
        "'2,0'",
      );
    });

    test('markup set through innerHTML adopts nested templates', () {
      expect(
        eval('''
          const d = document.createElement('div');
          d.innerHTML = '<template><p>x</p></template>';
          const t = d.firstChild;
          result = [t.childNodes.length, t.content.childNodes.length].join();
        '''),
        "'0,1'",
      );
    });
  });
}
