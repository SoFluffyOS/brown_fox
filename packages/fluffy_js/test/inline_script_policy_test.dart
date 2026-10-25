import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('inline scripts run only where the policy allows', () {
    final harness = DomHarness(
      '<html><body><p id="out"></p>'
      '<script>window.ran = (window.ran || "") + "a";</script>'
      '<script nonce="ok">window.ran = (window.ran || "") + "b";</script>'
      '</body></html>',
    );
    final seen = <String>[];
    harness.runtime.allowsInlineScript = (node, source) {
      seen.add(source.trim());
      return harness.arena.attribute(
            node,
            harness.arena.atoms.intern('nonce'),
          ) ==
          'ok';
    };
    harness.load();
    expect(harness.show('result = window.ran'), "'b'");
    expect(seen, [
      'window.ran = (window.ran || "") + "a";',
      'window.ran = (window.ran || "") + "b";',
    ]);
    expect(harness.reports.any((report) => report.contains('inline')), isTrue);
  });

  test('a refused inline handler does not run', () {
    final harness = DomHarness(
      '<html><body><button id="b" onclick="window.clicked = 1">x</button>'
      '</body></html>',
    );
    harness.runtime.allowsInlineScript = (node, source) => false;
    harness.load();
    harness.run('document.getElementById("b").click()');
    expect(harness.show('result = window.clicked'), 'undefined');
  });

  test('script-made inline scripts and modules ask too', () {
    final harness = DomHarness('<html><body></body></html>');
    harness.runtime.allowsInlineScript = (node, source) =>
        !source.contains('blocked');
    harness.load();
    harness.run(
      'for (const code of ["window.x = 1", "window.blocked = 1"]) {'
      ' const s = document.createElement("script"); s.textContent = code;'
      ' document.body.appendChild(s); }',
    );
    expect(harness.show('result = [window.x, window.blocked].join()'), "'1,'");
  });
}
