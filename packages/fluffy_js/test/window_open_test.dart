import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness _page() {
  final harness = DomHarness(
    '<html><body><button id="b">open</button></body></html>',
  )..load();
  harness.run(
    'document.getElementById("b").addEventListener("mousedown", () => {'
    ' window.answer = window.open(window.next, window.where, window.how); });',
  );
  return harness;
}

void _press(DomHarness harness, String script) {
  harness.run(script);
  harness.dispatch('mousedown', harness.byId('b'));
}

void main() {
  test('window.open in a press opens a tab and gives no opener', () {
    final harness = _page();
    _press(harness, 'window.next = "https://site.test/a";');
    expect(harness.environment.tabs, [
      (url: 'https://site.test/a', noReferrer: false),
    ]);
    expect(harness.environment.navigations, isEmpty);
    expect(harness.show('result = window.answer'), 'null');
  });

  test('the noreferrer feature sends no referrer, noopener changes none', () {
    final harness = _page();
    _press(
      harness,
      'window.next = "https://site.test/a"; window.where = "_blank";'
      'window.how = "noopener,noreferrer";',
    );
    _press(
      harness,
      'window.next = "https://site.test/b"; window.how = "noopener";',
    );
    _press(
      harness,
      'window.next = "https://site.test/c"; window.how = "noreferrer=0";',
    );
    expect(harness.environment.tabs, [
      (url: 'https://site.test/a', noReferrer: true),
      (url: 'https://site.test/b', noReferrer: false),
      (url: 'https://site.test/c', noReferrer: false),
    ]);
  });

  test('a popup without a user gesture is blocked', () {
    final harness = _page();
    harness.run('result = window.open("https://site.test/a")');
    expect(harness.environment.tabs, isEmpty);
    expect(harness.environment.navigations, isEmpty);
  });

  test('one gesture opens one tab', () {
    final harness = _page();
    harness.run(
      'document.getElementById("b").addEventListener("mousedown", () => {'
      ' window.open("https://site.test/second"); });',
    );
    _press(harness, 'window.next = "https://site.test/first";');
    expect(harness.environment.tabs.map((tab) => tab.url), [
      'https://site.test/first',
    ]);
  });

  test('_self navigates the page in place, without a gesture', () {
    final harness = _page();
    harness.run('window.open("https://site.test/here", "_self")');
    expect(harness.environment.navigations, ['https://site.test/here']);
    expect(harness.environment.tabs, isEmpty);
  });
}
