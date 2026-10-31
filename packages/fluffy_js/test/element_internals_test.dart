import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

const _face = '''
  class Face extends HTMLElement {
    static formAssociated = true;
    constructor() { super(); this.internals = this.attachInternals() }
  }
''';

void main() {
  group('attachInternals', () {
    test('gives an ElementInternals to a custom element, once', () {
      expect(
        eval('''
          class A extends HTMLElement {}
          customElements.define('x-a', A);
          const el = new A();
          const internals = el.attachInternals();
          let again;
          try { el.attachInternals() } catch (e) { again = e.name }
          result = [internals instanceof ElementInternals, again].join();
        '''),
        "'true,NotSupportedError'",
      );
    });

    test('refuses elements that are not custom, or turned it off', () {
      expect(
        eval('''
          class A extends HTMLElement { static disabledFeatures = ['internals'] }
          customElements.define('x-a', A);
          const out = [];
          for (const make of [() => document.createElement('div'),
            () => document.createElement('x-undefined'), () => new A()]) {
            try { make().attachInternals() } catch (e) { out.push(e.name) }
          }
          result = out.join();
        '''),
        "'NotSupportedError,NotSupportedError,NotSupportedError'",
      );
    });

    test('works in the constructor and for an upgraded element', () {
      expect(
        eval(
          '''
          class A extends HTMLElement {
            constructor() { super(); this.i = this.attachInternals() }
          }
          customElements.define('x-a', A);
          result = [document.querySelector('x-a').i instanceof ElementInternals,
            document.createElement('x-a').i.states.size].join();
        ''',
          html: '<html><body><x-a></x-a></body></html>',
        ),
        "'true,0'",
      );
    });

    test('shadowRoot reaches a closed shadow root', () {
      expect(
        eval('''
          class A extends HTMLElement {
            constructor() {
              super();
              this.i = this.attachInternals();
              this.attachShadow({mode: 'closed'}).innerHTML = '<b>x</b>';
            }
          }
          customElements.define('x-a', A);
          const el = new A();
          result = [el.shadowRoot, el.i.shadowRoot.firstChild.nodeName].join();
        '''),
        "',B'",
      );
    });
  });

  group('form-associated custom elements', () {
    test('form, labels and the form\'s elements', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          document.body.innerHTML = '<form id="f"></form>'
            + '<label id="l" for="e">t</label>';
          const form = document.getElementById('f');
          const el = document.createElement('x-face');
          el.id = 'e';
          const before = el.internals.form;
          form.appendChild(el);
          result = [before, el.internals.form === form, form.elements.length,
            form.elements[0] === el, el.internals.labels.length,
            el.internals.labels[0].id].join();
        '''),
        "',true,1,true,1,l'",
      );
    });

    test('a form attribute names the form, which may sit elsewhere', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          document.body.innerHTML = '<form id="f"></form>';
          const el = document.createElement('x-face');
          el.setAttribute('form', 'f');
          document.body.appendChild(el);
          const named = el.internals.form === document.getElementById('f');
          el.removeAttribute('form');
          result = [named, el.internals.form].join();
        '''),
        "'true,'",
      );
    });

    test('members for forms throw on an element that is not associated', () {
      expect(
        eval('''
          class A extends HTMLElement {}
          customElements.define('x-a', A);
          const i = new A().attachInternals();
          const out = [];
          for (const read of [() => i.form, () => i.labels, () => i.validity,
            () => i.setFormValue('x'), () => i.checkValidity()]) {
            try { read() } catch (e) { out.push(e.name) }
          }
          result = out.join();
        '''),
        "'NotSupportedError,NotSupportedError,NotSupportedError,"
        "NotSupportedError,NotSupportedError'",
      );
    });

    test(
      'setFormValue is what the form submits, under the element\'s name',
      () {
        expect(
          eval('''
          $_face
          customElements.define('x-face', Face);
          document.body.innerHTML = '<form id="f"></form>';
          const form = document.getElementById('f');
          const el = document.createElement('x-face');
          el.setAttribute('name', 'q');
          form.appendChild(el);
          el.internals.setFormValue('a b');
          const one = new FormData(form).getAll('q');
          el.internals.setFormValue(null);
          const none = new FormData(form).getAll('q');
          const data = new FormData();
          data.append('k', '1'); data.append('k', '2');
          el.internals.setFormValue(data);
          const many = new FormData(form).getAll('k');
          el.setAttribute('disabled', '');
          const off = new FormData(form).getAll('k');
          result = [one, none, many, off].map(a => a.join('+')).join('|');
        '''),
          "'a b||1+2|'",
        );
      },
    );

    test('a disabled fieldset keeps its value out of the form', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          document.body.innerHTML = '<form id="f"><fieldset id="s">'
            + '</fieldset></form>';
          const el = document.createElement('x-face');
          el.setAttribute('name', 'q');
          document.getElementById('s').appendChild(el);
          el.internals.setFormValue('v');
          const on = new FormData(document.getElementById('f')).getAll('q');
          document.getElementById('s').disabled = true;
          const off = new FormData(document.getElementById('f')).getAll('q');
          result = [on, off].join('|');
        '''),
        "'v|'",
      );
    });

    test('form callbacks: associated, disabled and reset', () {
      expect(
        eval('''
          const log = [];
          class A extends HTMLElement {
            static formAssociated = true;
            formAssociatedCallback(form) { log.push('assoc:' + (form && form.id)) }
            formDisabledCallback(disabled) { log.push('disabled:' + disabled) }
            formResetCallback() { log.push('reset') }
          }
          customElements.define('x-a', A);
          document.body.innerHTML = '<form id="f"></form>';
          const form = document.getElementById('f');
          const el = document.createElement('x-a');
          form.appendChild(el);
          el.setAttribute('disabled', '');
          el.removeAttribute('disabled');
          form.reset();
          el.remove();
          result = log.join();
        '''),
        "'assoc:f,disabled:true,disabled:false,reset,assoc:null'",
      );
    });

    test('an element upgraded inside a disabled fieldset hears about it', () {
      expect(
        eval(
          '''
          const log = [];
          class A extends HTMLElement {
            static formAssociated = true;
            formAssociatedCallback(form) { log.push('assoc:' + form.id) }
            formDisabledCallback(disabled) { log.push('disabled:' + disabled) }
            connectedCallback() { log.push('connected') }
          }
          customElements.define('x-a', A);
          result = log.join();
        ''',
          html:
              '<html><body><form id="f"><fieldset disabled><x-a></x-a>'
              '</fieldset></form></body></html>',
        ),
        "'connected,assoc:f,disabled:true'",
      );
    });

    test('disabled elements match :disabled, others :enabled', () {
      expect(
        eval('''
          $_face
          class Plain extends HTMLElement {}
          customElements.define('x-face', Face);
          customElements.define('x-plain', Plain);
          const el = new Face(), plain = new Plain();
          document.body.append(el, plain);
          const on = el.matches(':enabled');
          el.setAttribute('disabled', '');
          plain.setAttribute('disabled', '');
          result = [on, el.matches(':disabled'), plain.matches(':disabled')]
            .join();
        '''),
        "'true,true,false'",
      );
    });
  });

  group('validity', () {
    test('setValidity sets the flags, the message and :invalid', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          const el = new Face();
          document.body.appendChild(el);
          const i = el.internals;
          const start = [i.validity.valid, i.willValidate, i.validationMessage,
            el.matches(':valid')];
          i.setValidity({valueMissing: true}, 'Fill me');
          const bad = [i.validity.valid, i.validity.valueMissing,
            i.validationMessage, el.matches(':invalid')];
          i.setValidity({});
          result = [start, bad, [i.validity.valid, i.validationMessage]]
            .map(a => a.join('/')).join('|');
        '''),
        "'true/true//true|false/true/Fill me/true|true/'",
      );
    });

    test('setValidity needs a message for a flag, and an anchor inside', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          const i = new Face().internals;
          const out = [];
          for (const call of [() => i.setValidity({valueMissing: true}),
            () => i.setValidity({valueMissing: true}, 'm', document.body),
            () => i.setValidity()]) {
            try { call() } catch (e) { out.push(e.name) }
          }
          result = out.join();
        '''),
        "'TypeError,NotFoundError,TypeError'",
      );
    });

    test('checkValidity and reportValidity fire invalid; a disabled '
        'element is not validated but keeps its message', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          const el = new Face();
          document.body.appendChild(el);
          const log = [];
          el.addEventListener('invalid', e => log.push(e.bubbles, e.cancelable));
          el.internals.setValidity({customError: true}, 'no');
          log.push(el.internals.checkValidity(), el.internals.reportValidity());
          el.setAttribute('disabled', '');
          log.push(el.internals.willValidate, el.internals.checkValidity(),
            el.internals.validationMessage);
          result = log.join();
        '''),
        "'false,true,false,true,false,false,false,true,no'",
      );
    });

    test('a form with an invalid element fails its own check', () {
      expect(
        eval('''
          $_face
          customElements.define('x-face', Face);
          document.body.innerHTML = '<form id="f"></form>';
          const form = document.getElementById('f');
          const el = new Face();
          form.appendChild(el);
          const before = form.checkValidity();
          el.internals.setValidity({tooShort: true}, 'short');
          result = [before, form.checkValidity(), form.matches(':invalid'),
            el.internals.validity.tooShort].join();
        '''),
        "'true,false,true,true'",
      );
    });
  });

  group('states', () {
    test('the set holds names and :state() follows it', () {
      expect(
        eval('''
          class A extends HTMLElement {
            constructor() { super(); this.i = this.attachInternals() }
          }
          customElements.define('x-a', A);
          const el = new A();
          document.body.appendChild(el);
          const s = el.i.states;
          const out = [el.matches(':state(on)')];
          s.add('on'); s.add('b');
          out.push(el.matches(':state(on)'), el.matches(':state(off)'),
            s.size, s.has('b'), [...s].join('+'),
            document.querySelector('x-a:state(on)') === el);
          s.delete('on');
          out.push(el.matches(':state(on)'), s.delete('on'));
          s.clear();
          out.push(s.size);
          result = out.join();
        '''),
        "'false,true,false,2,true,on+b,true,false,false,0'",
      );
    });

    test('a style rule on :state() applies as the state comes and goes', () {
      expect(
        eval('''
          const style = document.createElement('style');
          style.textContent = 'x-a { color: rgb(1, 2, 3) } '
            + 'x-a:state(hot) { color: rgb(4, 5, 6) }';
          document.body.appendChild(style);
          class A extends HTMLElement {
            constructor() { super(); this.i = this.attachInternals() }
          }
          customElements.define('x-a', A);
          const el = new A();
          document.body.appendChild(el);
          const out = [getComputedStyle(el).color];
          el.i.states.add('hot');
          out.push(getComputedStyle(el).color);
          el.i.states.delete('hot');
          out.push(getComputedStyle(el).color);
          result = out.join('|');
        '''),
        "'rgb(1, 2, 3)|rgb(4, 5, 6)|rgb(1, 2, 3)'",
      );
    });

    test(':state() with no identifier is not a selector', () {
      expect(
        eval('''
          const out = [];
          for (const text of [':state()', ':state(a b)', ':state(1a)']) {
            try { document.querySelector(text); out.push('ok') }
            catch (e) { out.push(e.name) }
          }
          result = out.join();
        '''),
        "'SyntaxError,SyntaxError,SyntaxError'",
      );
    });
  });

  group('ARIA reflection', () {
    test('ElementInternals keeps its values apart from the attributes', () {
      expect(
        eval('''
          class A extends HTMLElement {}
          customElements.define('x-a', A);
          const el = new A();
          const i = el.attachInternals();
          const start = [i.role, i.ariaLabel];
          i.role = 'button'; i.ariaLabel = 'lbl'; i.ariaLevel = 3;
          const set = [i.role, i.ariaLabel, i.ariaLevel];
          i.ariaLabel = null;
          result = [start, set, [i.ariaLabel, el.getAttribute('role'),
            el.hasAttributes()]].map(a => a.join('/')).join('|');
        '''),
        "'/|button/lbl/3|//false'",
      );
    });

    test('Element reflects aria properties to attributes', () {
      expect(
        eval('''
          const b = document.createElement('div');
          const start = [b.role, b.ariaLabel];
          b.role = 'tab'; b.ariaChecked = 'mixed'; b.ariaHasPopup = 'menu';
          const set = [b.getAttribute('role'), b.getAttribute('aria-checked'),
            b.getAttribute('aria-haspopup'), b.ariaChecked];
          b.ariaChecked = null;
          result = [start, set, [b.hasAttribute('aria-checked')]]
            .map(a => a.join('/')).join('|');
        '''),
        "'/|tab/mixed/menu/mixed|false'",
      );
    });

    test('element reflection reads an id list or the elements set', () {
      expect(
        eval('''
          document.body.innerHTML = '<div id="a"></div><div id="b"></div>'
            + '<p id="p" aria-controls="b a missing"></p>';
          const p = document.getElementById('p');
          const byId = p.ariaControlsElements.map(e => e.id).join('+');
          p.ariaActiveDescendantElement = document.getElementById('b');
          const one = [p.getAttribute('aria-activedescendant'),
            p.ariaActiveDescendantElement.id].join('/');
          p.ariaActiveDescendantElement = null;
          result = [byId, one, p.hasAttribute('aria-activedescendant')].join('|');
        '''),
        "'b+a|/b|false'",
      );
    });
  });
}
