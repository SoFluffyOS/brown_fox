import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  DomHarness page() => DomHarness(
    '<html><body></body></html>',
    baseUrl: 'https://site.test/p/page.html',
  );

  test('without a host, document.cookie keeps its own name/value pairs', () {
    final dom = page()..load();
    dom.runtime.runScript('document.cookie = "a=1; path=/"; result = 1');
    expect(dom.show('result = document.cookie'), "'a=1'");
  });

  test('a host reads and takes writes to document.cookie', () {
    final dom = page();
    final written = <String>[];
    dom.runtime
      ..cookieReader = (() => 'host=cookie')
      ..cookieWriter = (cookie) {
        written.add(cookie);
        return true;
      };
    dom.load();
    expect(
      dom.show('document.cookie = "x=1; Max-Age=5"; result = document.cookie'),
      "'host=cookie'",
    );
    expect(written, ['x=1; Max-Age=5']);
  });

  test('a host that declines a write leaves it to the runtime', () {
    final dom = page();
    dom.runtime
      ..cookieReader = (() => null)
      ..cookieWriter = (_) => false;
    dom.load();
    expect(
      dom.show('document.cookie = "k=v"; result = document.cookie'),
      "'k=v'",
    );
  });
}
