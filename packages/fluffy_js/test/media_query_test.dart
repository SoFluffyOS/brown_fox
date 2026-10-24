import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('matchMedia returns a MediaQueryList that reports changes', () {
    final dom = DomHarness('<html><body></body></html>');
    dom.styles.setEnvironment(const MediaEnvironment(width: 500, height: 600));
    dom.run('''
      globalThis.log = [];
      globalThis.mql = matchMedia('(min-width: 600px)');
      mql.addEventListener('change', e => log.push('change:' + e.matches + ':' + e.media));
      mql.onchange = e => log.push('onchange:' + e.matches);
      mql.addListener(e => log.push('legacy:' + e.matches));
      log.push('start:' + mql.matches);
    ''');
    dom.styles.setEnvironment(const MediaEnvironment(width: 700, height: 600));
    dom.advance(20);
    dom.styles.setEnvironment(const MediaEnvironment(width: 710, height: 600));
    dom.advance(20);
    dom.styles.setEnvironment(const MediaEnvironment(width: 100, height: 600));
    dom.advance(20);
    expect(
      dom.show("result = log.join('|')"),
      "'start:false|onchange:true|change:true:(min-width: 600px)|legacy:true|onchange:false|change:false:(min-width: 600px)|legacy:false'",
    );
    expect(
      dom.show(
        'result = [mql instanceof MediaQueryList, mql instanceof EventTarget, mql.media].join()',
      ),
      "'true,true,(min-width: 600px)'",
    );
  });

  test('prefers-color-scheme changes notify listeners', () {
    final dom = DomHarness('<html><body></body></html>');
    dom.styles.setEnvironment(const MediaEnvironment(width: 500, height: 600));
    dom.run('''
      globalThis.out = [];
      const dark = matchMedia('(prefers-color-scheme: dark)');
      globalThis.dark = dark;
      dark.addEventListener('change', e => out.push(e.matches));
    ''');
    dom.styles.setEnvironment(
      const MediaEnvironment(width: 500, height: 600, prefersDark: true),
    );
    dom.advance(20);
    expect(dom.show('result = out.join() + dark.matches'), "'truetrue'");
  });

  test('CSSStyleDeclaration, DOMTokenList and DOMStringMap exist', () {
    final dom = DomHarness(
      '<html><body><div id="d" class="a" data-x="1"></div></body></html>',
    );
    expect(
      dom.show('''
        const d = document.getElementById('d');
        result = [d.style instanceof CSSStyleDeclaration, d.classList instanceof DOMTokenList,
          d.dataset instanceof DOMStringMap, getComputedStyle(d) instanceof CSSStyleDeclaration].join();
      '''),
      "'true,true,true,true'",
    );
  });
}
