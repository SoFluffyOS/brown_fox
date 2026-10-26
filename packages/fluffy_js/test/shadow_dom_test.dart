import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

void main() {
  group('attachShadow', () {
    test('creates a shadow root with mode and host', () {
      expect(
        eval('''
          const host = document.createElement('div');
          const root = host.attachShadow({ mode: 'open' });
          result = [root.mode, root.host === host, host.shadowRoot === root,
            root instanceof ShadowRoot, root instanceof DocumentFragment,
            root.nodeType, root.nodeName].join();
        '''),
        "'open,true,true,true,true,11,#document-fragment'",
      );
    });

    test('a closed root is hidden from shadowRoot', () {
      expect(
        eval('''
          const host = document.createElement('div');
          const root = host.attachShadow({ mode: 'closed' });
          result = [host.shadowRoot, root.mode].join();
        '''),
        "',closed'",
      );
    });

    test('errors', () {
      expect(
        eval('''
          const out = [];
          const host = document.createElement('div');
          try { host.attachShadow({}) } catch (e) { out.push(e.name) }
          try { document.createElement('img').attachShadow({ mode: 'open' }) } catch (e) { out.push(e.name) }
          host.attachShadow({ mode: 'open' });
          try { host.attachShadow({ mode: 'open' }) } catch (e) { out.push(e.name) }
          document.createElement('my-el').attachShadow({ mode: 'open' });
          result = out.join();
        '''),
        "'TypeError,NotSupportedError,NotSupportedError'",
      );
    });

    test('the shadow tree is separate from the light tree', () {
      expect(
        eval('''
          const host = document.createElement('div');
          document.body.appendChild(host);
          host.innerHTML = '<p id="light">l</p>';
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<p id="inner">i</p><slot></slot>';
          result = [
            document.getElementById('light') !== null,
            String(document.getElementById('inner')),
            root.getElementById('inner') !== null,
            document.querySelectorAll('p').length,
            root.querySelectorAll('p').length,
            host.children.length,
            root.children.length,
            host.firstChild.parentNode === host,
            root.firstChild.parentNode === root,
            String(root.firstChild.parentElement),
            root.isConnected,
            root.firstChild.isConnected,
          ].join();
        '''),
        "'true,null,true,1,1,1,2,true,true,null,true,true'",
      );
    });
  });

  group('slots', () {
    const page =
        '<html><body><div id="host"><b id="a" slot="x">a</b><i id="d">d</i>'
        '<u id="n" slot="none">n</u></div></body></html>';

    test('assignedNodes, assignedElements and assignedSlot', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<slot id="def"></slot><slot id="nx" name="x"></slot>';
          const def = root.getElementById('def'), nx = root.getElementById('nx');
          result = [
            def.assignedNodes().map(n => n.nodeName).join('+'),
            nx.assignedElements().map(n => n.id).join('+'),
            document.getElementById('a').assignedSlot === nx,
            String(document.getElementById('n').assignedSlot),
            nx.name, def.name === '',
          ].join('|');
        ''', html: page),
        "'I|a|true|null|x|true'",
      );
    });

    test('flatten resolves fallback content and nested slots', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<slot id="none" name="zz"><em>fb</em></slot>';
          const slot = root.getElementById('none');
          result = [slot.assignedNodes().length,
            slot.assignedNodes({ flatten: true }).map(n => n.nodeName).join()].join('|');
        ''', html: page),
        "'0|EM'",
      );
    });

    test('slotchange fires when assignment changes', () async {
      final dom = DomHarness(page);
      dom.run('''
        window.log = [];
        const host = document.getElementById('host');
        const root = host.attachShadow({ mode: 'open' });
        root.innerHTML = '<slot id="def"></slot>';
        root.getElementById('def').addEventListener('slotchange', e => {
          log.push(e.type + ':' + e.target.id + ':' + e.bubbles + ':' + e.composed);
        });
        result = 1;
      ''');
      dom.advance(10);
      dom.run(
        "document.getElementById('host').appendChild(document.createElement('s'))",
      );
      dom.advance(10);
      // Once for the first assignment, once for the node added after.
      expect(
        dom.show('result = log.join()'),
        "'slotchange:def:true:false,slotchange:def:true:false'",
      );
    });
  });

  group('events', () {
    const page =
        '<html><body><div id="host"><b id="light">l</b></div></body></html>';

    test('listeners outside see the host as the target', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<span id="inner">i</span>';
          const inner = root.getElementById('inner');
          const seen = [];
          inner.addEventListener('click', e => seen.push('inner:' + e.target.id));
          root.addEventListener('click', e => seen.push('root:' + e.target.id));
          host.addEventListener('click', e => seen.push('host:' + e.target.id));
          document.addEventListener('click', e => seen.push('doc:' + e.target.id));
          inner.dispatchEvent(new Event('click', { bubbles: true, composed: true }));
          result = seen.join();
        ''', html: page),
        "'inner:inner,root:inner,host:host,doc:host'",
      );
    });

    test('an event that is not composed stops at the shadow root', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<span id="inner">i</span>';
          const seen = [];
          root.addEventListener('ping', () => seen.push('root'));
          host.addEventListener('ping', () => seen.push('host'));
          document.addEventListener('ping', () => seen.push('doc'));
          window.addEventListener('ping', () => seen.push('win'));
          root.getElementById('inner').dispatchEvent(new Event('ping', { bubbles: true }));
          result = seen.join();
        ''', html: page),
        "'root'",
      );
    });

    test('slotted nodes bubble through their slot', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<div id="wrap"><slot id="s"></slot></div>';
          const seen = [];
          root.getElementById('wrap').addEventListener('click', e => seen.push('wrap'));
          root.getElementById('s').addEventListener('click', e => seen.push('slot'));
          host.addEventListener('click', e => seen.push('host:' + e.target.id));
          document.getElementById('light').dispatchEvent(new Event('click', { bubbles: true }));
          result = seen.join();
        ''', html: page),
        "'slot,wrap,host:light'",
      );
    });

    test('composedPath lists the whole path through an open root', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const open = host.attachShadow({ mode: 'open' });
          open.innerHTML = '<span id="inner">i</span>';
          const names = n => n === window ? 'window' : n.nodeName || n.id;
          let inside, outside;
          open.getElementById('inner').addEventListener('x', e => inside = e.composedPath().map(names).join());
          document.addEventListener('x', e => outside = e.composedPath().map(names).join());
          open.getElementById('inner').dispatchEvent(new Event('x', { bubbles: true, composed: true }));
          result = [inside, outside].join('|');
        ''', html: page),
        "'SPAN,#document-fragment,DIV,BODY,HTML,#document,window|SPAN,#document-fragment,DIV,BODY,HTML,#document,window'",
      );
    });

    test('getRootNode with and without composed', () {
      expect(
        eval('''
          const host = document.getElementById('host');
          const root = host.attachShadow({ mode: 'open' });
          root.innerHTML = '<span id="inner">i</span>';
          const inner = root.getElementById('inner');
          result = [inner.getRootNode() === root,
            inner.getRootNode({ composed: true }) === document,
            host.getRootNode() === document].join();
        ''', html: page),
        "'true,true,true'",
      );
    });
  });

  group('custom elements with shadow roots', () {
    test(
      'connectedCallback sees its shadow tree, and nested elements connect',
      () {
        expect(
          eval('''
          const log = [];
          class Inner extends HTMLElement { connectedCallback() { log.push('inner') } }
          class Outer extends HTMLElement {
            constructor() { super(); this.attachShadow({ mode: 'open' }).innerHTML = '<x-inner></x-inner>' }
            connectedCallback() { log.push('outer:' + this.shadowRoot.children.length) }
          }
          customElements.define('x-inner', Inner);
          customElements.define('x-outer', Outer);
          document.body.appendChild(document.createElement('x-outer'));
          result = log.join();
        '''),
          "'outer:1,inner'",
        );
      },
    );
  });

  group('element.part', () {
    const page =
        '<html><head><style>#h::part(x) { color: rgb(0, 255, 0) }</style></head>'
        '<body><div id="h"></div></body></html>';

    test('is a token list over the part attribute', () {
      expect(
        eval('''
          const el = document.createElement('div');
          el.part.add('a', 'b');
          el.part.toggle('c');
          el.part.remove('a');
          const first = [el.getAttribute('part'), el.part.length,
            el.part.contains('b'), el.part instanceof DOMTokenList].join();
          el.part = 'x y';
          result = first + '|' + el.part.value + '|' + el.part[1];
        '''),
        "'b c,2,true,true|x y|y'",
      );
    });

    test('adding a part restyles the element through ::part()', () {
      final dom = DomHarness(page);
      dom.run('''
        const root = document.getElementById('h').attachShadow({ mode: 'open' });
        root.innerHTML = '<p id="p">x</p>';
        globalThis.p = root.getElementById('p');
      ''');
      dom.styles.resolveDirty();
      const read = 'result = getComputedStyle(p).color';
      expect(dom.show(read), "'rgb(0, 0, 0)'");
      dom.run("p.part.add('x')");
      dom.styles.resolveDirty();
      expect(dom.show(read), "'rgb(0, 255, 0)'");
    });
  });

  group('focus', () {
    const page = '<html><body><div id="h"></div><input id="out"></body></html>';

    test('delegatesFocus reads what the root was attached with', () {
      expect(
        eval('''
          const a = document.createElement('div').attachShadow({ mode: 'open', delegatesFocus: true });
          const b = document.createElement('div').attachShadow({ mode: 'open' });
          result = [a.delegatesFocus, b.delegatesFocus].join();
        '''),
        "'true,false'",
      );
    });

    test('a declarative root can delegate focus', () {
      final dom = DomHarness(
        '<html><body><div id="h"><template shadowrootmode="open" '
        'shadowrootdelegatesfocus><input></template></div></body></html>',
      );
      dom.arena.shadow.adoptDeclarative(dom.parsed.root);
      expect(
        dom.show(
          "result = document.getElementById('h').shadowRoot.delegatesFocus",
        ),
        'true',
      );
    });

    test('activeElement is retargeted to the tree that asks', () {
      final dom = DomHarness(page);
      dom.run('''
        const root = document.getElementById('h').attachShadow({ mode: 'open' });
        root.innerHTML = '<input id="in">';
        globalThis.root = root;
      ''');
      final root = dom.arena.shadow.rootOf(
        dom.arena.elementById(dom.arena.atoms.intern('h')),
      );
      final inner = dom.arena.firstChildIdx[root];
      dom.runtime.activeElement = () => inner;
      expect(
        dom.show('''
          const h = document.getElementById('h');
          result = [document.activeElement === h, root.activeElement.id,
            document.activeElement.id].join();
        '''),
        "'true,in,h'",
      );
      dom.runtime.activeElement = () =>
          dom.arena.elementById(dom.arena.atoms.intern('out'));
      expect(
        dom.show(
          'result = [document.activeElement.id, root.activeElement].join()',
        ),
        "'out,'",
      );
    });
  });
  test('an event at the window of a page with a shadow tree reaches its '
      'listeners', () {
    expect(
      eval('''
        document.createElement('div').attachShadow({ mode: 'open' });
        const seen = [];
        addEventListener('ping', (event) => seen.push(event.target === window));
        dispatchEvent(new Event('ping'));
        result = seen.join();
      '''),
      "'true'",
    );
  });
}
