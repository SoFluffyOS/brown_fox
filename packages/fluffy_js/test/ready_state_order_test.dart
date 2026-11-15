import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('the document is interactive once parsed, before deferred scripts and '
      'modules run, and DOMContentLoaded follows them', () {
    final dom = DomHarness(
      '<html><head><script>var order = [];'
      'document.addEventListener("readystatechange", () =>'
      ' order.push("change " + document.readyState));'
      'document.addEventListener("DOMContentLoaded", () =>'
      ' order.push("dcl " + document.readyState));'
      'window.addEventListener("load", () =>'
      ' order.push("load " + document.readyState));</script>'
      '<script defer src="d.js"></script></head><body>'
      '<script>order.push("inline " + document.readyState);</script>'
      '<script type="module">order.push("module " + document.readyState);'
      '</script></body></html>',
      scripts: {'d.js': 'order.push("defer " + document.readyState);'},
    )..load();
    expect(
      dom.run('result = order.join("|");'),
      'inline loading|change interactive|defer interactive|'
      'module interactive|dcl interactive|change complete|load complete',
    );
  });
}
