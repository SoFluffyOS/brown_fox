import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page(String rootStyle) => DomHarness(
  '<html><head><style>html { $rootStyle } #box { scroll-behavior: smooth }'
  '</style></head><body><div id="box"></div><p id="target">x</p></body>'
  '</html>',
);

List<bool> smoothness(DomHarness harness) => [
  for (final scroll in harness.environment.scrolls) scroll.smooth,
];

void main() {
  test('a scroll method returns a promise of an uninterrupted scroll', () {
    final harness = page('');
    harness.run('''
      const box = document.getElementById('box');
      const calls = [box.scrollIntoView(), box.scrollTo(0, 1), box.scrollBy(0, 1),
        box.scroll(0, 1), scrollTo(0, 1), scroll(0, 1), scrollBy(0, 1)];
      globalThis.out = calls.map(c => Object.prototype.toString.call(c)).join();
      Promise.all(calls).then(v => { out += '|' + v.map(r => JSON.stringify(r)).join(); });
    ''');
    harness.advance(10);
    expect(
      harness.show('result = out'),
      "'${List.filled(7, '[object Promise]').join(',')}|"
      "${List.filled(7, '{"interrupted":false}').join(',')}'",
    );
  });

  test('a root with scroll-behavior smooth animates scripted scrolls', () {
    final harness = page('scroll-behavior: smooth')
      ..run(
        'scrollTo(0, 100); scrollTo({ top: 50 }); '
        'scrollTo({ top: 10, behavior: "instant" }); scrollBy(0, 5); '
        'document.documentElement.scrollTop = 20;',
      );
    expect(smoothness(harness), [true, true, false, true, true]);
    expect(harness.environment.scrolls.map((scroll) => scroll.top), [
      100,
      50,
      10,
      15,
      20,
    ]);
  });

  test('without it only behavior smooth animates', () {
    final harness = page('')
      ..run(
        'scrollTo(0, 100); scroll({ top: 50, behavior: "smooth" }); '
        'scrollBy({ top: 5, behavior: "auto" });',
      );
    expect(smoothness(harness), [false, true, false]);
  });

  test('scrollIntoView follows behavior, block and scroll-behavior', () {
    final harness = page('scroll-behavior: smooth');
    final target = harness.arena.elementById(
      harness.arena.atoms.lookup('target'),
    );
    harness.environment.boxes[target] = (
      x: 0,
      y: 1000,
      width: 100,
      height: 20,
    );
    harness.run(
      'const t = document.getElementById("target"); t.scrollIntoView(); '
      't.scrollIntoView({ behavior: "instant", block: "center" }); '
      't.scrollIntoView(false);',
    );
    expect(smoothness(harness), [true, false, true]);
    expect(harness.environment.scrolls.map((scroll) => scroll.top), [
      1000,
      1000 + 10 - 300,
      1000 + 20 - 600,
    ]);
  });

  test('an element scroll follows the element scroll-behavior', () {
    final harness = page('')
      ..run(
        'const box = document.getElementById("box"); '
        'box.scrollTo({ top: 30 }); box.scrollTop = 40; '
        'box.scrollTo({ top: 50, behavior: "instant" });',
      );
    expect(smoothness(harness), [true, true, false]);
    expect(harness.environment.scrolls.map((scroll) => scroll.node), [
      isNot(-1),
      isNot(-1),
      isNot(-1),
    ]);
  });
}
