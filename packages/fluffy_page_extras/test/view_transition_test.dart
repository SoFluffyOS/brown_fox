import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:test/test.dart';

/// Runs [setup], lets [frames] frames pass, and reads `log` joined.
String run(String setup, {int frames = 4, DomHarness? page}) {
  final harness =
      page ??
      DomHarness(
        '<html><body></body></html>',
        extensions: const [PageExtrasExtension()],
      );
  harness.run('window.log = []; $setup');
  for (var frame = 0; frame < frames; frame++) {
    harness.advance(16);
  }
  return harness.show('result = log.join()');
}

const _watch = '''
  const vt = document.startViewTransition(() => { log.push('callback') });
  vt.updateCallbackDone.then(() => log.push('updateCallbackDone'));
  vt.ready.then(() => log.push('ready'), e => log.push('ready-rejected:' + e.name));
  vt.finished.then(() => log.push('finished'), e => log.push('finished-rejected:' + e.name));
  log.push('returned');
''';

void main() {
  group('document.startViewTransition', () {
    test('runs the callback at the next frame and settles the promises '
        'in order', () {
      expect(
        run(_watch),
        "'returned,callback,updateCallbackDone,ready,finished'",
      );
    });

    test(':active-view-transition matches the root while a transition '
        'runs', () {
      expect(
        run('''
          const root = document.documentElement;
          const vt = document.startViewTransition(() => {});
          log.push(root.matches(':active-view-transition'),
            document.body.matches(':active-view-transition'));
          vt.finished.then(() => log.push(root.matches(':active-view-transition')));
        '''),
        "'true,false,false'",
      );
    });

    test('the callback is not run before the frame', () {
      expect(run(_watch, frames: 0), "'returned'");
    });

    test('updateCallbackDone waits for the promise the callback gives', () {
      expect(
        run('''
          const vt = document.startViewTransition(() =>
            new Promise(done => setTimeout(() => { log.push('inner'); done() }, 20)));
          vt.updateCallbackDone.then(() => log.push('done'));
          vt.ready.then(() => log.push('ready'));
          vt.finished.then(() => log.push('finished'));
        ''', frames: 10),
        "'inner,done,ready,finished'",
      );
    });

    test('a callback that throws rejects every promise with its error', () {
      expect(
        run('''
          const vt = document.startViewTransition(() => { throw new TypeError('boom') });
          for (const name of ['updateCallbackDone', 'ready', 'finished']) {
            vt[name].then(() => log.push(name), e => log.push(name + ':' + e.name + e.message));
          }
        '''),
        "'updateCallbackDone:TypeErrorboom,ready:TypeErrorboom,"
        "finished:TypeErrorboom'",
      );
    });

    test('works without a callback', () {
      expect(
        run('''
          const vt = document.startViewTransition();
          vt.updateCallbackDone.then(() => log.push('done'));
          vt.finished.then(() => log.push('finished'));
        '''),
        "'done,finished'",
      );
    });

    test('takes the callback and the types as an options object', () {
      expect(
        run('''
          const vt = document.startViewTransition({
            update: () => log.push('update'), types: ['a', 'b', 'a'] });
          log.push([...vt.types].join('+'), vt.types.size, vt.types.has('b'));
          vt.finished.then(() => log.push('finished'));
        '''),
        "'a+b,2,true,update,finished'",
      );
    });

    test('refuses arguments that are not a callback or options', () {
      expect(
        run('''
          for (const argument of [1, 'x', {update: 5}, {types: 5}]) {
            try { document.startViewTransition(argument); log.push('ok') }
            catch (e) { log.push(e.name) }
          }
          document.startViewTransition(null).finished.then(() => log.push('null'));
        '''),
        "'TypeError,TypeError,TypeError,TypeError,null'",
      );
    });

    test('skipTransition rejects ready, still runs the callback and '
        'finishes', () {
      expect(
        run('''
          const vt = document.startViewTransition(() => log.push('callback'));
          vt.skipTransition();
          vt.updateCallbackDone.then(() => log.push('done'));
          vt.ready.catch(e => log.push('ready-rejected:' + e.name));
          vt.finished.then(() => log.push('finished'));
          log.push('returned');
        '''),
        "'returned,ready-rejected:AbortError,callback,done,finished'",
      );
    });

    test('a new transition skips the one before it', () {
      expect(
        run('''
          const first = document.startViewTransition(() => log.push('one'));
          const second = document.startViewTransition(() => log.push('two'));
          first.ready.catch(e => log.push('first-ready:' + e.name));
          second.ready.then(() => log.push('second-ready'));
          log.push(document.activeViewTransition === second);
        '''),
        "'true,first-ready:AbortError,one,two,second-ready'",
      );
    });

    test('activeViewTransition is the running one, then null', () {
      expect(
        run('''
          const vt = document.startViewTransition();
          log.push(document.activeViewTransition === vt);
          vt.finished.then(() => log.push(document.activeViewTransition));
        '''),
        "'true,'",
      );
    });

    test('a page that is not shown skips at once', () {
      final harness = DomHarness(
        '<html><body></body></html>',
        extensions: const [PageExtrasExtension()],
      );
      harness.runtime.setVisible(visible: false);
      expect(
        run('''
          const vt = document.startViewTransition(() => log.push('callback'));
          vt.ready.catch(e => log.push('ready:' + e.name));
          vt.finished.then(() => log.push('finished'));
        ''', page: harness),
        "'ready:InvalidStateError,callback,finished'",
      );
    });

    test('the page is changed by the callback', () {
      final harness = DomHarness(
        '<html><body><p id="p">old</p></body></html>',
        extensions: const [PageExtrasExtension()],
      );
      run('''
          document.startViewTransition(() => { document.getElementById('p').textContent = 'new' });
        ''', page: harness);
      expect(
        harness.show("result = document.getElementById('p').textContent"),
        "'new'",
      );
    });

    test('is on elements as well, scoped to the element', () {
      expect(
        run('''
          const vt = document.body.startViewTransition(() => log.push('callback'));
          log.push(vt.transitionRoot === document.body,
            document.body.activeViewTransition === vt,
            document.activeViewTransition);
          vt.finished.then(() => log.push('finished'));
        '''),
        "'true,true,,callback,finished'",
      );
    });

    test('must be called on the document', () {
      expect(
        run('''
          try { document.startViewTransition.call({}, () => {}) }
          catch (e) { log.push(e.name, e.message) }
        '''),
        "'TypeError,Illegal invocation'",
      );
    });
  });
}
