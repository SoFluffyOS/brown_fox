import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  String eval(String source, [DomHarness? dom]) =>
      (dom ?? DomHarness('<html><body><div id="a"></div></body></html>')).show(
        source,
      );

  group('EventTarget', () {
    test('script objects can listen and dispatch', () {
      expect(
        eval('''
          const target = new EventTarget();
          const seen = [];
          const once = e => seen.push('once:' + e.type);
          target.addEventListener('ping', e => seen.push('a:' + (e.target === target)));
          target.addEventListener('ping', once, { once: true });
          target.dispatchEvent(new Event('ping'));
          target.dispatchEvent(new Event('ping'));
          result = seen.join();
        '''),
        "'a:true,once:ping,a:true'",
      );
    });

    test('subclasses work and handleEvent objects are accepted', () {
      expect(
        eval('''
          class Bus extends EventTarget { emit(x) { this.dispatchEvent(new CustomEvent('x', { detail: x })); } }
          const bus = new Bus();
          let got;
          bus.addEventListener('x', { handleEvent(e) { got = e.detail; } });
          bus.emit(42);
          result = [got, bus instanceof EventTarget, document.body instanceof EventTarget].join();
        '''),
        "'42,true,true'",
      );
    });

    test('removeEventListener and stopImmediatePropagation', () {
      expect(
        eval('''
          const t = new EventTarget(); const log = [];
          const f = () => log.push('f');
          t.addEventListener('e', f); t.removeEventListener('e', f);
          t.addEventListener('e', e => { log.push('1'); e.stopImmediatePropagation(); });
          t.addEventListener('e', () => log.push('2'));
          t.dispatchEvent(new Event('e'));
          result = log.join();
        '''),
        "'1'",
      );
    });

    test('canceling a cancelable event reports through dispatchEvent', () {
      expect(
        eval('''
          const t = new EventTarget();
          t.addEventListener('e', e => e.preventDefault());
          result = [t.dispatchEvent(new Event('e', { cancelable: true })), t.dispatchEvent(new Event('e'))].join();
        '''),
        "'false,true'",
      );
    });
  });

  group('events', () {
    test('event classes carry default fields', () {
      expect(
        eval('''
          const m = new MouseEvent('click');
          const k = new KeyboardEvent('keydown', { key: 'a' });
          const w = new WheelEvent('wheel', { deltaY: 5 });
          const p = new ProgressEvent('progress', { loaded: 3 });
          const e = new ErrorEvent('error', { message: 'x' });
          result = [m.clientX, m.button, k.key, k.code, w.deltaY, w.deltaX, p.loaded, p.total, e.message,
            w instanceof MouseEvent, m instanceof UIEvent, new MessageEvent('m').data].join();
        '''),
        "'0,0,a,,5,0,3,0,x,true,true,'",
      );
    });

    test('initEvent and legacy createEvent', () {
      expect(
        eval('''
          const e = document.createEvent('Event');
          e.initEvent('boom', true, true);
          let hit = '';
          document.body.addEventListener('boom', ev => { hit = ev.type + ev.bubbles + ev.eventPhase; });
          document.getElementById('a').dispatchEvent(e);
          result = hit;
        '''),
        "'boomtrue3'",
      );
    });

    test('dispatch on window and document nodes keeps target semantics', () {
      expect(
        eval('''
          let t, c;
          document.getElementById('a').addEventListener('x', e => { t = e.target.id; c = e.currentTarget.id; });
          document.getElementById('a').dispatchEvent(new Event('x'));
          result = [t, c].join();
        '''),
        "'a,a'",
      );
    });
  });

  group('DOMException', () {
    test('has names, codes and constants', () {
      expect(
        eval('''
          const e = new DOMException('nope', 'NotFoundError');
          result = [e.name, e.message, e.code, DOMException.NOT_FOUND_ERR, e instanceof Error,
            e instanceof DOMException, String(e)].join('|');
        '''),
        "'NotFoundError|nope|8|8|true|true|NotFoundError: nope'",
      );
    });

    test('errors the DOM throws are DOMExceptions', () {
      expect(
        eval('''
          try { document.body.appendChild(document.body) } catch (e) {
            result = [e instanceof DOMException, e.name, e.code].join();
          }
        '''),
        "'true,HierarchyRequestError,3'",
      );
    });
  });

  group('AbortSignal', () {
    test('abort fires the event and sets reason', () {
      expect(
        eval('''
          const c = new AbortController();
          let fired = 0;
          c.signal.addEventListener('abort', () => fired++);
          const before = c.signal.aborted;
          c.abort();
          c.abort();
          result = [before, c.signal.aborted, fired, c.signal.reason.name, c.signal instanceof AbortSignal].join();
        '''),
        "'false,true,1,AbortError,true'",
      );
    });

    test('abort with a reason, throwIfAborted, static helpers', () {
      expect(
        eval('''
          const c = new AbortController();
          c.abort('why');
          let threw;
          try { c.signal.throwIfAborted() } catch (e) { threw = e }
          const s = AbortSignal.abort();
          const any = AbortSignal.any([new AbortController().signal, s]);
          result = [c.signal.reason, threw, s.aborted, any.aborted].join();
        '''),
        "'why,why,true,true'",
      );
    });

    test('timeout aborts later with a TimeoutError', () {
      final dom = DomHarness('<html></html>');
      dom.run('globalThis.s = AbortSignal.timeout(50);');
      expect(dom.show('result = s.aborted'), 'false');
      dom.advance(60);
      expect(
        dom.show('result = s.aborted + s.reason.name'),
        "'trueTimeoutError'",
      );
    });

    test('a listener option with signal removes the listener on abort', () {
      expect(
        eval('''
          const c = new AbortController(); const t = new EventTarget(); let n = 0;
          t.addEventListener('e', () => n++, { signal: c.signal });
          t.dispatchEvent(new Event('e'));
          c.abort();
          t.dispatchEvent(new Event('e'));
          result = n;
        '''),
        '1',
      );
    });
  });
}
