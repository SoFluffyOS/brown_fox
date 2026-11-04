import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:test/test.dart';

void main() {
  test('without the extension indexedDB and caches are absent', () {
    final dom = DomHarness(
      '<p id="out"></p><script>'
      "document.getElementById('out').textContent = ["
      "'indexedDB' in window, typeof indexedDB, typeof IDBKeyRange,"
      'typeof IDBVersionChangeEvent,'
      "'caches' in window, typeof Cache,"
      "window.indexedDB ? 'idb' : 'memory'].join();"
      '</script>',
    ).load();
    expect(
      dom.arena.textContent(dom.byId('out')),
      'false,undefined,undefined,undefined,false,undefined,memory',
    );
  });

  test('with it they are there, and made only when a page uses them', () {
    final dom = DomHarness(
      '<p id="p">x</p>',
      baseUrl: 'https://site.test/',
      extensions: const [StorageExtension()],
    );
    dom.run('result = document.getElementById("p").textContent');
    final store = dom.vm.globalObject.lookup('IDBObjectStore');
    final proto = switch (store) {
      final JsObject constructor => constructor.lookup('prototype'),
      _ => null,
    };
    expect(proto is JsObject && proto.isPendingFill, isTrue);
    expect(
      dom.show(
        "result = ['indexedDB' in window, typeof indexedDB.open, "
        'typeof caches.open]',
      ),
      "[ true, 'function', 'function' ]",
    );
  });
}
