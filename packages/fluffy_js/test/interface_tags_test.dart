import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness(
  '<html><body><div id=a>text<!--note--></div></body></html>',
).show(source);

void main() {
  group('Object.prototype.toString names the interface', () {
    test('of nodes', () {
      expect(
        eval('''
          const tag = (value) => Object.prototype.toString.call(value);
          const div = document.getElementById('a');
          result = [
            tag(document), tag(document.documentElement), tag(document.body),
            tag(div), tag(div.firstChild), tag(div.lastChild),
            tag(document.createDocumentFragment()),
            tag(document.createElementNS('http://www.w3.org/2000/svg', 'svg')),
            tag(document.createElement('x-thing')),
          ].join(' ');
        '''),
        "'[object HTMLDocument] [object HTMLHtmlElement] [object HTMLBodyElement] "
        '[object HTMLDivElement] [object Text] [object Comment] '
        '[object DocumentFragment] [object SVGSVGElement] '
        "[object HTMLElement]'",
      );
    });

    test('of window and its members', () {
      expect(
        eval('''
          const tag = (value) => Object.prototype.toString.call(value);
          result = [
            tag(window), tag(globalThis), tag(location), tag(navigator),
            tag(history), tag(document.body.style), tag(new Event('x')),
            tag(document.querySelectorAll('div')), tag(document.implementation),
          ].join(' ');
        '''),
        "'[object Window] [object Window] [object Location] [object Navigator] "
        '[object History] [object CSSStyleDeclaration] [object Event] '
        "[object NodeList] [object DOMImplementation]'",
      );
    });

    test('while the language classes keep their own names', () {
      expect(
        eval('''
          const tag = (value) => Object.prototype.toString.call(value);
          result = [
            tag({}), tag([]), tag(() => 1), tag(new Error('x')), tag(/x/),
            tag(new Date(0)), tag(new Map()), tag(Promise.resolve()),
            tag(new Uint8Array(1)), tag(Object.create(null)),
          ].join(' ');
        '''),
        "'[object Object] [object Array] [object Function] [object Error] "
        '[object RegExp] [object Date] [object Map] [object Promise] '
        "[object Uint8Array] [object Object]'",
      );
    });
  });

  group('window and document classes', () {
    test('window is a Window and an EventTarget', () {
      expect(
        eval('''
          result = [
            typeof Window, window instanceof Window, window instanceof EventTarget,
            Object.getPrototypeOf(window) === Window.prototype,
            Window.prototype[Symbol.toStringTag],
            document instanceof HTMLDocument, document instanceof Document,
            document.constructor === HTMLDocument,
            Object.getOwnPropertyNames(HTMLDivElement.prototype).length >= 0,
            HTMLDivElement.prototype.hasOwnProperty(Symbol.toStringTag),
          ].join(' ');
        '''),
        "'function true true true Window true true true true true'",
      );
    });

    test('a jQuery-style plain object check rejects window and nodes', () {
      expect(
        eval('''
          const fnToString = Function.prototype.toString;
          const objectSource = fnToString.call(Object);
          function isPlainObject(obj) {
            if (!obj || Object.prototype.toString.call(obj) !== '[object Object]') return false;
            const proto = Object.getPrototypeOf(obj);
            if (!proto) return true;
            const Ctor = Object.prototype.hasOwnProperty.call(proto, 'constructor') && proto.constructor;
            return typeof Ctor === 'function' && fnToString.call(Ctor) === objectSource;
          }
          result = [
            isPlainObject(window), isPlainObject(document), isPlainObject(document.body),
            isPlainObject(location), isPlainObject({ a: 1 }),
          ].join(' ');
        '''),
        "'false false false false true'",
      );
    });
  });
}
