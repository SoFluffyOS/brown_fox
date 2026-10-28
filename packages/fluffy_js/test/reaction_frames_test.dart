import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const String _elements = '''
  var log = [];
  class Loud extends HTMLElement {
    connectedCallback() { log.push('connected ' + this.id); }
    disconnectedCallback() { log.push('disconnected ' + this.id); }
    static get observedAttributes() { return ['tone']; }
    attributeChangedCallback(name, before, after) {
      log.push(name + ' ' + before + '>' + after);
    }
  }
  customElements.define('x-loud', Loud);
''';

DomHarness page() => DomHarness('<div id="host"></div>')..run(_elements);

String logOf(DomHarness dom) => dom.show('result = log.join();');

void main() {
  group('reactions run as frames after the DOM call', () {
    test('a callback runs before the call returns to script', () {
      final dom = page();
      dom.run('''
        const el = document.createElement('x-loud');
        el.id = 'a';
        document.getElementById('host').appendChild(el);
        log.push('after append');
        el.setAttribute('tone', 'low');
        log.push('after set');
        el.remove();
        log.push('after remove');
      ''');
      expect(
        logOf(dom),
        "'connected a,after append,tone null>low,after set,"
        "disconnected a,after remove'",
      );
    });

    test('markup parsed by innerHTML connects its elements in order', () {
      final dom = page();
      dom.run('''
        document.getElementById('host').innerHTML =
          '<x-loud id="b" tone="hi"></x-loud><x-loud id="c"></x-loud>';
        log.push('after markup');
      ''');
      expect(
        logOf(dom),
        "'tone null>hi,connected b,connected c,after markup'",
      );
    });

    test('a callback that throws is reported and the call goes on', () {
      final dom = DomHarness('<div id="host"></div>');
      dom.run('''
        var log = [];
        class Fails extends HTMLElement {
          connectedCallback() { throw new Error('broken ' + this.id); }
        }
        customElements.define('x-fails', Fails);
        const host = document.getElementById('host');
        for (const id of ['a', 'b']) {
          const el = document.createElement('x-fails');
          el.id = id;
          try {
            host.appendChild(el);
            log.push('appended ' + id);
          } catch (error) {
            log.push('caught ' + id);
          }
        }
      ''');
      expect(logOf(dom), "'appended a,appended b'");
      expect(dom.reports.join('\n'), contains('broken a'));
      expect(dom.reports.join('\n'), contains('broken b'));
    });

    test('define upgrades the elements already in the page in order', () {
      final dom = DomHarness(
        '<x-late id="a"></x-late><div><x-late id="b"></x-late></div>',
      );
      dom.run('''
        var log = [];
        class Late extends HTMLElement {
          constructor() { super(); log.push('made ' + this.id); }
          connectedCallback() { log.push('connected ' + this.id); }
        }
        customElements.define('x-late', Late);
        log.push('defined');
      ''');
      expect(
        logOf(dom),
        "'made a,connected a,made b,connected b,defined'",
      );
    });

    test(
      'a long callback under a DOM call is sliced and keeps order',
      () async {
        final dom = DomHarness('<div id="host"></div>');
        dom.run('''
        var log = [];
        class Slow extends HTMLElement {
          connectedCallback() {
            let n = 0;
            for (let i = 0; i < 30000; i++) n += i;
            log.push('connected ' + n);
          }
        }
        customElements.define('x-slow', Slow);
      ''');
        dom.runtime
          ..runsTasksBetweenFrames = true
          ..taskSlice = Duration.zero;
        dom.runtime.runScript('''
        Promise.resolve().then(() => log.push('micro'));
        document.getElementById('host').appendChild(
          document.createElement('x-slow'),
        );
        log.push('after append');
      ''');
        expect(dom.runtime.isBusy, isTrue);
        final stops = dom.vm.suspensions;
        var turns = 0;
        while (dom.runtime.isBusy && turns < 20000) {
          await Future<void>.delayed(Duration.zero);
          turns++;
        }
        expect(dom.vm.suspensions - stops, greaterThan(2));
        dom.runtime.taskSlice = null;
        expect(logOf(dom), "'connected 449985000,after append,micro'");
      },
    );

    test(
      'constructors define runs on the elements already in the page are '
      'sliced, keep their order and are followed by their callbacks',
      () async {
        final dom = DomHarness(
          '<x-heavy id="a" tone="1"></x-heavy><div><x-heavy id="b"></x-heavy>'
          '</div>',
        );
        dom.run('var log = [];');
        dom.runtime
          ..runsTasksBetweenFrames = true
          ..taskSlice = Duration.zero;
        dom.runtime.runScript('''
        class Heavy extends HTMLElement {
          static get observedAttributes() { return ['tone']; }
          constructor() {
            super();
            let n = 0;
            for (let i = 0; i < 30000; i++) n += i;
            log.push('made ' + this.id + ' ' + n);
          }
          attributeChangedCallback(name, before, after) {
            log.push(name + ' ' + after);
          }
          connectedCallback() { log.push('connected ' + this.id); }
        }
        customElements.define('x-heavy', Heavy);
        log.push('defined ' + (document.getElementById('b') instanceof Heavy));
      ''');
        expect(dom.runtime.isBusy, isTrue);
        final stops = dom.vm.suspensions;
        var turns = 0;
        while (dom.runtime.isBusy && turns < 20000) {
          await Future<void>.delayed(Duration.zero);
          turns++;
        }
        expect(dom.vm.suspensions - stops, greaterThan(2));
        dom.runtime.taskSlice = null;
        expect(
          logOf(dom),
          "'made a 449985000,tone 1,connected a,made b 449985000,connected b,"
          "defined true'",
        );
      },
    );

    test('a constructor that throws in an upgrade is reported and the next '
        'element is upgraded', () {
      final dom = DomHarness('<x-odd id="a"></x-odd><x-odd id="b"></x-odd>');
      dom.run('''
        var log = [];
        class Odd extends HTMLElement {
          constructor() {
            super();
            if (this.id === 'a') throw new Error('odd ' + this.id);
            log.push('made ' + this.id);
          }
          connectedCallback() { log.push('connected ' + this.id); }
        }
        customElements.define('x-odd', Odd);
        log.push('defined');
      ''');
      expect(logOf(dom), "'connected a,made b,connected b,defined'");
      expect(dom.reports.join('\n'), contains('odd a'));
    });
  });
}
