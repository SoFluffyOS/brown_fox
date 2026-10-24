import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

Future<void> settle(DomHarness dom) async {
  for (var round = 0; round < 4; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(5);
  }
}

DomHarness page() => DomHarness(
  '<html><body></body></html>',
  baseUrl: 'https://site.test/app/',
);

void main() {
  group('navigator', () {
    test('plain properties', () {
      final dom = page();
      expect(eval(dom, 'navigator.webdriver'), 'false');
      expect(eval(dom, 'navigator.product'), 'Gecko');
      expect(eval(dom, 'navigator.appName'), 'Netscape');
      expect(eval(dom, 'navigator.doNotTrack'), 'null');
      expect(eval(dom, 'navigator.plugins.length'), '0');
      expect(eval(dom, 'navigator.javaEnabled()'), 'false');
      expect(eval(dom, 'navigator instanceof Navigator'), 'true');
      expect(eval(dom, 'navigator.deviceMemory'), '8');
      expect(eval(dom, 'navigator.sendBeacon("/log", "x")'), 'true');
    });

    test('userAgentData answers high entropy hints', () async {
      final dom = page();
      dom.run('''
        globalThis.out = '';
        out += navigator.userAgentData.mobile + navigator.userAgentData.platform;
        navigator.userAgentData.getHighEntropyValues(['architecture']).then(v => { out += ':' + v.architecture; });
      ''');
      await settle(dom);
      expect(eval(dom, 'out'), 'falseLinux:x86');
    });

    test('serviceWorker is present and refuses to register', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        out.push('serviceWorker' in navigator, String(navigator.serviceWorker.controller));
        navigator.serviceWorker.register('/sw.js').catch(e => out.push(e.name));
        navigator.serviceWorker.getRegistrations().then(r => out.push(r.length));
      ''');
      await settle(dom);
      expect(
        eval(dom, 'out.join()'),
        'true,null,SecurityError,0',
      );
    });

    test('permissions, storage, connection and locks', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        navigator.permissions.query({ name: 'notifications' }).then(s => out.push(s.state));
        navigator.storage.estimate().then(e => out.push(e.quota > 0));
        navigator.locks.request('x', async lock => lock.name).then(v => out.push(v));
        out.push(navigator.connection.effectiveType);
      ''');
      await settle(dom);
      expect(eval(dom, 'out.join()'), '4g,prompt,true,x');
    });

    test('geolocation and media devices say no', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        navigator.geolocation.getCurrentPosition(() => out.push('ok'), e => out.push('denied' + e.code));
        navigator.mediaDevices.getUserMedia({ video: true }).catch(e => out.push(e.name));
        navigator.mediaDevices.enumerateDevices().then(d => out.push(d.length));
      ''');
      await settle(dom);
      expect(
        eval(dom, 'out.slice().sort().join()'),
        '0,NotAllowedError,denied1',
      );
    });

    test('clipboard is an event target with read and write', () {
      final dom = page();
      expect(eval(dom, 'navigator.clipboard instanceof EventTarget'), 'true');
      expect(eval(dom, 'typeof navigator.clipboard.write'), 'function');
      expect(eval(dom, 'typeof navigator.clipboard.read'), 'function');
    });
  });

  group('window globals', () {
    test('screen has an orientation', () {
      final dom = page();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 800;
      expect(eval(dom, 'screen.orientation.type'), 'portrait-primary');
      expect(eval(dom, 'screen.pixelDepth'), '24');
      expect(eval(dom, 'screen instanceof Screen'), 'true');
    });

    test('visualViewport follows the viewport', () {
      final dom = page();
      dom.environment
        ..viewportWidth = 500
        ..viewportHeight = 300;
      expect(
        eval(dom, 'visualViewport.width + "x" + visualViewport.height'),
        '500x300',
      );
      expect(eval(dom, 'visualViewport.scale'), '1');
    });

    test('origin, secure context and window state', () {
      final dom = page();
      expect(eval(dom, 'origin'), 'https://site.test');
      expect(eval(dom, 'isSecureContext'), 'true');
      expect(eval(dom, 'crossOriginIsolated'), 'false');
      expect(eval(dom, 'name === ""'), 'true');
      expect(eval(dom, 'opener'), 'null');
      expect(eval(dom, 'closed'), 'false');
      expect(eval(dom, 'frames.length'), '0');
    });

    test('scheduler posts tasks and yields', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        scheduler.postTask(() => 'task', { delay: 10 }).then(v => out.push(v));
        scheduler.yield().then(() => out.push('yielded'));
      ''');
      await settle(dom);
      dom.advance(50);
      await settle(dom);
      expect(eval(dom, 'out.join()'), 'yielded,task');
    });

    test('Notification refuses permission', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [Notification.permission];
        Notification.requestPermission().then(p => out.push(p));
      ''');
      await settle(dom);
      expect(eval(dom, 'out.join()'), 'denied,denied');
    });

    test('window event handler properties exist', () {
      final dom = page();
      expect(eval(dom, 'typeof window.onunhandledrejection'), 'object');
      expect(eval(dom, 'typeof window.onstorage'), 'object');
      expect(eval(dom, 'typeof window.onpageshow'), 'object');
    });

    test('clearImmediate cancels setImmediate', () {
      final dom = page();
      dom.run(
        'globalThis.n = 0; const id = setImmediate(() => n++); clearImmediate(id);',
      );
      dom.advance(10);
      expect(eval(dom, 'n'), '0');
    });
  });

  group('error events', () {
    test('a thrown error reaches window error listeners', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        addEventListener('error', e => { out.push(e.message, e.error.message); e.preventDefault(); });
        setTimeout(() => { throw new Error('boom'); }, 0);
      ''');
      dom.advance(5);
      expect(eval(dom, 'out[1]'), 'boom');
      expect(eval(dom, 'out[0].includes("boom")'), 'true');
      expect(dom.reports, isEmpty);
    });

    test('an unprevented error is still reported', () {
      final dom = page();
      dom.run('setTimeout(() => { throw new Error("loud"); }, 0);');
      dom.advance(5);
      expect(dom.reports.single, contains('loud'));
    });

    test('reportError dispatches without throwing', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        addEventListener('error', e => { out.push(e.error); e.preventDefault(); });
        reportError('x');
      ''');
      expect(eval(dom, 'out[0]'), 'x');
    });

    test('unhandled rejections fire unhandledrejection', () async {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        addEventListener('unhandledrejection', e => { out.push(e.reason); e.preventDefault(); });
        Promise.reject('nope');
      ''');
      await settle(dom);
      expect(eval(dom, 'out[0]'), 'nope');
      expect(dom.reports, isEmpty);
    });

    test('an error thrown by an error listener does not recurse', () {
      final dom = page();
      dom.run('''
        addEventListener('error', () => { throw new Error('again'); });
        setTimeout(() => { throw new Error('first'); }, 0);
      ''');
      dom.advance(5);
      expect(dom.reports.length, greaterThanOrEqualTo(1));
    });
  });
}
