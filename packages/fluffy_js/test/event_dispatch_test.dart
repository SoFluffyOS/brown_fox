import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const page = '''
<div id="outer"><div id="mid"><button id="btn">go</button></div></div>
''';

void main() {
  group('capture and bubble', () {
    test(
      'capture runs from the window down, then the target, then bubbles',
      () {
        final dom = DomHarness(page);
        expect(
          dom.run('''
const log = [];
const add = (t, name, cap) => t.addEventListener('click', e => log.push(name + ':' + e.eventPhase), cap);
add(window, 'wb', false); add(window, 'wc', true);
add(document, 'db', false); add(document, 'dc', true);
add(document.getElementById('outer'), 'ob', false);
add(document.getElementById('outer'), 'oc', true);
add(document.getElementById('btn'), 'tb', false);
add(document.getElementById('btn'), 'tc', true);
document.getElementById('btn').dispatchEvent(new Event('click', {bubbles: true}));
result = log.join(' ');
'''),
          'wc:1 dc:1 oc:1 tc:2 tb:2 ob:3 db:3 wb:3',
        );
      },
    );

    test('a non-bubbling event still captures', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
const log = [];
document.addEventListener('x', () => log.push('dc'), true);
document.addEventListener('x', () => log.push('db'));
document.getElementById('btn').addEventListener('x', () => log.push('t'));
document.getElementById('btn').dispatchEvent(new Event('x'));
result = log.join();
'''),
        'dc,t',
      );
    });

    test('stopPropagation in the capture phase hides the target', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
const log = [];
document.getElementById('outer').addEventListener('click', e => { e.stopPropagation(); log.push('o'); }, true);
document.getElementById('btn').addEventListener('click', () => log.push('t'));
document.getElementById('btn').dispatchEvent(new Event('click', {bubbles: true}));
result = log.join();
'''),
        'o',
      );
    });

    test('host events capture too', () {
      final dom = DomHarness(page);
      dom.run('''
globalThis.log = [];
document.addEventListener('click', () => log.push('dc'), {capture: true});
document.getElementById('btn').addEventListener('click', () => log.push('t'));
document.addEventListener('click', () => log.push('db'));
''');
      dom.dispatch('click', dom.byId('btn'));
      expect(dom.run('result = log.join();'), 'dc,t,db');
    });

    test('a listener removed during dispatch does not run', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
const log = [];
const b = document.getElementById('btn');
const second = () => log.push('second');
b.addEventListener('x', () => { log.push('first'); b.removeEventListener('x', second); });
b.addEventListener('x', second);
b.dispatchEvent(new Event('x'));
result = log.join();
'''),
        'first',
      );
    });

    test('removeEventListener matches the capture flag', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
let n = 0;
const f = () => n++;
const b = document.getElementById('btn');
b.addEventListener('x', f, true);
b.addEventListener('x', f, false);
b.removeEventListener('x', f);
b.dispatchEvent(new Event('x'));
b.removeEventListener('x', f, {capture: true});
b.dispatchEvent(new Event('x'));
result = n;
'''),
        1,
      );
    });
  });

  group('listener options', () {
    test('once removes after the first call', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
let n = 0;
const b = document.getElementById('btn');
b.addEventListener('x', () => n++, {once: true});
b.dispatchEvent(new Event('x')); b.dispatchEvent(new Event('x'));
result = n;
'''),
        1,
      );
    });

    test('a passive listener cannot cancel', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
const b = document.getElementById('btn');
b.addEventListener('x', e => e.preventDefault(), {passive: true});
const e = new Event('x', {cancelable: true});
const ok = b.dispatchEvent(e);
b.addEventListener('y', e => e.preventDefault());
const e2 = new Event('y', {cancelable: true});
result = [ok, e.defaultPrevented, b.dispatchEvent(e2), e2.defaultPrevented].join();
'''),
        'true,false,false,true',
      );
    });

    test('an abort signal removes the listener', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
let n = 0;
const c = new AbortController();
const b = document.getElementById('btn');
b.addEventListener('x', () => n++, {signal: c.signal});
b.dispatchEvent(new Event('x'));
c.abort();
b.dispatchEvent(new Event('x'));
b.addEventListener('x', () => n += 100, {signal: c.signal});
b.dispatchEvent(new Event('x'));
document.addEventListener('x', () => n += 1000, {signal: c.signal});
b.dispatchEvent(new Event('x', {bubbles: true}));
result = n;
'''),
        1,
      );
    });

    test('an event cannot be dispatched while it is dispatching', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
const b = document.getElementById('btn');
b.addEventListener('x', e => { try { b.dispatchEvent(e); } catch (err) { globalThis.err = err.name; } });
b.dispatchEvent(new Event('x'));
result = globalThis.err;
'''),
        'InvalidStateError',
      );
    });
  });

  group('document lifecycle', () {
    test('DOMContentLoaded reaches window listeners and load follows', () {
      final dom = DomHarness('''
<html><body><script>
globalThis.log = [];
window.addEventListener('DOMContentLoaded', e => log.push('w-dcl:' + e.target.nodeType));
document.addEventListener('DOMContentLoaded', () => log.push('d-dcl:' + document.readyState));
document.addEventListener('readystatechange', () => log.push('rsc:' + document.readyState));
window.addEventListener('load', () => log.push('load:' + document.readyState));
</script></body></html>
''').load();
      expect(
        dom.run('result = log.join(" ");'),
        'rsc:interactive d-dcl:interactive w-dcl:9 rsc:complete load:complete',
      );
    });

    test('deferred scripts run before DOMContentLoaded', () {
      final dom = DomHarness(
        '''
<html><body><script>
globalThis.log = [];
document.addEventListener('DOMContentLoaded', () => log.push('dcl'));
window.addEventListener('load', () => log.push('load'));
</script><script defer src="d.js"></script><script>log.push('inline');</script></body></html>
''',
        scripts: {'d.js': "log.push('deferred');"},
      ).load();
      expect(dom.run('result = log.join();'), 'inline,deferred,dcl,load');
    });

    test('on-handler properties exist for lifecycle and pointer events', () {
      final dom = DomHarness(
        '<html><body><script>'
        'globalThis.log = [];'
        'document.onreadystatechange = () => log.push(document.readyState);'
        'window.onpointerup = () => log.push("pu");'
        'document.body.onfocusin = () => log.push("fi");'
        '</script></body></html>',
      ).load();
      expect(dom.run('result = log.join();'), 'interactive,complete');
      expect(
        dom.run(
          'document.body.dispatchEvent(new Event("focusin"));'
          'result = typeof window.onpointerup + typeof document.onreadystatechange + log.length;',
        ),
        'functionfunction3',
      );
    });
  });
}
