import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

void main() {
  group('customElements', () {
    test('define and get', () {
      expect(
        eval('''
          class A extends HTMLElement {}
          customElements.define('x-a', A);
          result = [customElements.get('x-a') === A, customElements.get('x-b'),
            customElements.getName(A)].join();
        '''),
        "'true,,x-a'",
      );
    });

    test('invalid and duplicate names throw DOMExceptions', () {
      expect(
        eval('''
          class A extends HTMLElement {}
          class B extends HTMLElement {}
          const out = [];
          try { customElements.define('nodash', A) } catch (e) { out.push(e.name) }
          try { customElements.define('Bad-Name', A) } catch (e) { out.push(e.name) }
          customElements.define('x-a', A);
          try { customElements.define('x-a', B) } catch (e) { out.push(e.name) }
          try { customElements.define('x-c', A) } catch (e) { out.push(e.name) }
          result = out.join();
        '''),
        "'SyntaxError,SyntaxError,NotSupportedError,NotSupportedError'",
      );
    });

    test('createElement and new run the constructor', () {
      expect(
        eval('''
          let made = 0;
          class A extends HTMLElement { constructor() { super(); made++; this.ready = true } }
          customElements.define('x-a', A);
          const one = document.createElement('x-a');
          const two = new A();
          result = [made, one instanceof A, one instanceof HTMLElement,
            one.ready, two.localName, one.isConnected].join();
        '''),
        "'2,true,true,true,x-a,false'",
      );
    });

    test('define upgrades the page\'s elements in document order, '
        'not in the order they were made', () {
      expect(
        eval(
          '''
          const late = document.createElement('x-a');
          late.id = 'late';
          document.body.insertBefore(late, document.body.firstChild);
          const host = document.getElementById('host').attachShadow({mode: 'open'});
          host.innerHTML = '<x-a id="shadow"></x-a>';
          const order = [];
          class A extends HTMLElement { constructor() { super(); order.push(this.id) } }
          customElements.define('x-a', A);
          result = order.join();
          ''',
          html:
              '<html><body><p><x-a id="one"></x-a></p><div id="host"></div>'
              '<x-a id="two"></x-a><template><x-a id="t"></x-a></template>'
              '</body></html>',
        ),
        "'late,one,two'",
      );
    });

    test('elements already in the page are upgraded on define', () {
      expect(
        eval(
          '''
          const before = document.querySelector('x-a').constructor === HTMLElement;
          class A extends HTMLElement { connectedCallback() { this.textContent = 'hi' } }
          customElements.define('x-a', A);
          const el = document.querySelector('x-a');
          result = [before, el instanceof A, el.textContent].join();
        ''',
          html: '<html><body><x-a></x-a></body></html>',
        ),
        "'true,true,hi'",
      );
    });

    test('connected and disconnected callbacks follow the tree', () {
      expect(
        eval('''
          const log = [];
          class A extends HTMLElement {
            connectedCallback() { log.push('in:' + this.id) }
            disconnectedCallback() { log.push('out:' + this.id) }
          }
          customElements.define('x-a', A);
          const el = document.createElement('x-a');
          el.id = 'e';
          log.push('made');
          document.body.appendChild(el);
          log.push('appended');
          el.remove();
          log.push('removed');
          result = log.join();
        '''),
        "'made,in:e,appended,out:e,removed'",
      );
    });

    test('attributeChangedCallback reports observed attributes only', () {
      expect(
        eval('''
          const log = [];
          class A extends HTMLElement {
            static get observedAttributes() { return ['a'] }
            attributeChangedCallback(name, was, now) { log.push([name, was, now].join('>')) }
          }
          customElements.define('x-a', A);
          const el = new A();
          el.setAttribute('a', '1');
          el.setAttribute('b', 'ignored');
          el.setAttribute('a', '2');
          el.removeAttribute('a');
          result = log.join('|');
        '''),
        "'a>>1|a>1>2|a>2>'",
      );
    });

    test(
      'attributes present at upgrade are reported after the constructor',
      () {
        expect(
          eval(
            '''
          const log = [];
          class A extends HTMLElement {
            static observedAttributes = ['k'];
            constructor() { super(); log.push('ctor') }
            attributeChangedCallback(n, o, v) { log.push('attr:' + v) }
            connectedCallback() { log.push('connected') }
          }
          customElements.define('x-a', A);
          result = log.join();
        ''',
            html: '<html><body><x-a k="v"></x-a></body></html>',
          ),
          "'ctor,attr:v,connected'",
        );
      },
    );

    test('innerHTML on a connected element upgrades what it parses', () {
      expect(
        eval('''
          const log = [];
          class A extends HTMLElement { connectedCallback() { log.push(this.id) } }
          customElements.define('x-a', A);
          document.body.innerHTML = '<x-a id="one"></x-a><div><x-a id="two"></x-a></div>';
          result = log.join();
        '''),
        "'one,two'",
      );
    });

    test('whenDefined resolves with the constructor', () async {
      final dom = DomHarness('<html><body></body></html>');
      dom.run('''
        var got = 'pending';
        customElements.whenDefined('x-a').then(c => { got = c.name });
        class XA extends HTMLElement {}
        customElements.define('x-a', XA);
        result = 1;
      ''');
      dom.advance(10);
      expect(dom.show('result = got'), "'XA'");
    });

    test(':defined matches built-ins and upgraded custom elements', () {
      expect(
        eval(
          '''
          const before = document.querySelectorAll(':defined').length;
          const undefinedBefore = document.querySelectorAll(':not(:defined)').length;
          customElements.define('x-a', class extends HTMLElement {});
          result = [before, undefinedBefore,
            document.querySelectorAll(':not(:defined)').length].join();
        ''',
          html: '<html><head></head><body><x-a></x-a><p></p></body></html>',
        ),
        "'4,1,0'",
      );
    });

    test('a constructor that throws is reported and the page continues', () {
      final dom = DomHarness(
        '<html><body><x-a></x-a><x-b></x-b></body></html>',
      );
      dom.run('''
        customElements.define('x-a', class extends HTMLElement { constructor() { super(); throw new Error('boom') } });
        customElements.define('x-b', class extends HTMLElement { constructor() { super(); this.ok = 1 } });
        result = 1;
      ''');
      expect(dom.reports.any((r) => r.contains('boom')), isTrue);
      expect(dom.show("result = document.querySelector('x-b').ok"), '1');
    });
  });
}
