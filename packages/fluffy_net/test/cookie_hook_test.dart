import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:test/test.dart';

void main() {
  DomHarness page() => DomHarness(
    '<html><body></body></html>',
    baseUrl: 'https://site.test/p/page.html',
    extensions: const [NetExtension()],
  );

  void lend(DomHarness dom, _Jar jar) => dom.runtime.hostServices.cookies = jar;

  test('without a host, document.cookie keeps its own name/value pairs', () {
    final dom = page()..load();
    dom.runtime.runScript('document.cookie = "a=1; path=/"; result = 1');
    expect(dom.show('result = document.cookie'), "'a=1'");
  });

  test('a host reads and takes writes to document.cookie', () {
    final dom = page();
    final jar = _Jar(value: 'host=cookie', takes: true);
    lend(dom, jar);
    dom.load();
    expect(
      dom.show('document.cookie = "x=1; Max-Age=5"; result = document.cookie'),
      "'host=cookie'",
    );
    expect(jar.written, ['x=1; Max-Age=5']);
  });

  test('a host that declines a write leaves it to the runtime', () {
    final dom = page();
    lend(dom, _Jar(value: null, takes: false));
    dom.load();
    expect(
      dom.show('document.cookie = "k=v"; result = document.cookie'),
      "'k=v'",
    );
  });

  test('the jar is read when the page asks, so a host may lend it late', () {
    final dom = page()..load();
    lend(dom, _Jar(value: 'late=1', takes: true));
    expect(dom.show('result = document.cookie'), "'late=1'");
  });

  test('without the extension the document is cookie-averse', () {
    final dom = DomHarness(
      '<html><body></body></html>',
      baseUrl: 'https://site.test/p/page.html',
    )..load();
    expect(
      dom.show('document.cookie = "k=v"; result = document.cookie'),
      "''",
    );
  });
}

final class _Jar implements HostCookies {
  _Jar({required this.value, required this.takes});

  final String? value;
  final bool takes;
  final List<String> written = [];

  @override
  String? read() => value;

  @override
  bool write(String cookie) {
    written.add(cookie);
    return takes;
  }
}
