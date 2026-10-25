import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('classic scripts marked nomodule do not run, modules do', () {
    // Next.js and other bundlers ship their polyfills this way; running
    // them replaced built-ins with slower script versions.
    final dom = DomHarness(
      '<html><body>'
      '<script nomodule>window.inline = 1;</script>'
      '<script noModule="" defer src="polyfills.js"></script>'
      '<script>window.classic = 1;</script>'
      '<script type="module" nomodule>window.module = 1;</script>'
      '<script>var s = document.createElement("script");'
      's.setAttribute("nomodule", ""); s.textContent = "window.added = 1";'
      'document.body.appendChild(s);</script>'
      '</body></html>',
      scripts: {'polyfills.js': 'window.polyfills = 1;'},
    )..load();
    for (var step = 0; step < 5; step++) {
      dom.advance(20);
    }
    expect(
      dom.run(
        'result = [typeof inline, typeof polyfills, typeof classic, '
        'typeof module, typeof added].join();',
      ),
      'undefined,undefined,number,number,undefined',
    );
  });
}
