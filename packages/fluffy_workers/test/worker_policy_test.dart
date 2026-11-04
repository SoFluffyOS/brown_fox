import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_workers/fluffy_workers.dart';
import 'package:test/test.dart';

const _directive = "script-src 'self'";

DomHarness _page(Map<String, String> scripts) {
  final harness = DomHarness(
    '<html><body></body></html>',
    scripts: scripts,
    extensions: const [WorkersExtension()],
  );
  harness.runtime.evalDirective = () => _directive;
  return harness..load();
}

String _run(DomHarness dom, String source) {
  dom.run('globalThis.log = [];\n$source');
  for (var step = 0; step < 40; step++) {
    dom.advance(1);
  }
  return dom.show("result = log.join('|')");
}

void main() {
  test('eval and Function in a worker follow the page policy', () {
    final dom = _page({
      'w.js': '''
        const answers = [];
        try { eval("1 + 1"); answers.push("ran"); }
        catch (error) { answers.push(error.name); }
        try { new Function("return 1"); answers.push("ran"); }
        catch (error) { answers.push(error.name); }
        answers.push(String(eval(5)));
        postMessage(answers.join(","));
      ''',
    });
    expect(
      _run(dom, '''
        const w = new Worker("w.js");
        w.onmessage = (e) => log.push(e.data);
      '''),
      "'EvalError,EvalError,5'",
    );
    expect(
      dom.reports.where((text) => text.startsWith('Refused to evaluate')),
      hasLength(2),
    );
  });

  test('a string timer in a worker is refused and answers 0', () {
    final dom = _page({
      'w.js': '''
        globalThis.ran = false;
        const id = setTimeout("globalThis.ran = true", 0);
        const other = setInterval("globalThis.ran = true", 0);
        setTimeout(() => postMessage([id, other, ran].join(",")), 5);
      ''',
    });
    expect(
      _run(dom, '''
        const w = new Worker("w.js");
        w.onmessage = (e) => log.push(e.data);
      '''),
      "'0,0,false'",
    );
  });

  test('a worker under no policy compiles strings, string timers included', () {
    final dom = DomHarness(
      '<html><body></body></html>',
      extensions: const [WorkersExtension()],
      scripts: {
        'w.js': '''
          globalThis.ran = false;
          setTimeout("globalThis.ran = true", 0);
          setTimeout(() => postMessage([eval("1 + 1"), ran].join(",")), 5);
        ''',
      },
    )..load();
    expect(
      _run(dom, '''
        const w = new Worker("w.js");
        w.onmessage = (e) => log.push(e.data);
      '''),
      "'2,true'",
    );
  });

  test('a violation in a worker reaches the worker, not the page', () {
    final dom = _page({
      'w.js': '''
        const seen = [];
        addEventListener("securitypolicyviolation", (e) =>
          seen.push([e.blockedURI, e.effectiveDirective].join(" ")));
        try { eval("1"); } catch (error) {}
        setTimeout(() => postMessage(seen.join("|")), 5);
      ''',
    });
    dom.runtime.evalDirective = () {
      dom.runtime.firePolicyViolation(0, const {
        'blockedURI': 'eval',
        'effectiveDirective': 'script-src',
      });
      return _directive;
    };
    expect(
      _run(dom, '''
        document.addEventListener("securitypolicyviolation",
          () => log.push("page heard"));
        const w = new Worker("w.js");
        w.onmessage = (e) => log.push(e.data);
      '''),
      "'eval script-src'",
    );
  });
}
