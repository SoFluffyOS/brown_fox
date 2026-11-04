import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('without the extension its APIs are absent and pages fall back', () {
    final dom = DomHarness(
      '<div id="out"></div><script>'
      'var el = document.getElementById("out");'
      'var parts = [typeof document.startViewTransition,'
      ' "fullscreenEnabled" in document, typeof el.requestFullscreen,'
      ' "clipboard" in navigator, typeof CompressionStream,'
      ' typeof DecompressionStream, typeof ViewTransition];'
      'function update() { parts.push("updated"); }'
      'if (document.startViewTransition) document.startViewTransition(update);'
      ' else update();'
      'el.textContent = parts.join();'
      '</script>',
    ).load();
    expect(
      dom.arena.textContent(dom.byId('out')),
      'undefined,false,undefined,false,undefined,undefined,undefined,updated',
    );
  });
}
