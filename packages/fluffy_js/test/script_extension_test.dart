import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

final class _Beacon {
  var open = false;
}

/// A made-up API group: a `Beacon` constructor and `document.beaconCount`.
final class _BeaconExtension implements ScriptExtension {
  const _BeaconExtension();

  @override
  void install(ScriptRealm realm) {
    final vm = realm.vm;
    final state = _Beacon();
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Beacon',
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, target) {
        state.open = true;
        return JsObject(vm.prototypeFor(target, proto));
      },
    );
    vm.accessor(realm.ctx.documentProto, 'beaconCount', (_, _) => 1);
    realm
      ..provide(state)
      ..blockPageCacheWhile(() => state.open);
  }
}

void main() {
  test('an extension defines its globals, tagged like built-in ones', () {
    final page = DomHarness(
      '<p>x</p>',
      extensions: const [_BeaconExtension()],
    );
    expect(
      page.show(
        'result = [typeof Beacon, document.beaconCount, '
        'Object.prototype.toString.call(new Beacon())]',
      ),
      "[ 'function', 1, '[object Beacon]' ]",
    );
  });

  test('without the extension its globals are absent, not stubs', () {
    final page = DomHarness('<p>x</p>');
    expect(
      page.show(
        "result = [typeof Beacon, 'Beacon' in window, "
        "'beaconCount' in document]",
      ),
      "[ 'undefined', false, false ]",
    );
    expect(page.runtime.extension<_Beacon>(), isNull);
  });

  test('the host reaches what an extension provided', () {
    final page = DomHarness(
      '<p>x</p>',
      extensions: const [_BeaconExtension()],
    );
    final beacon = page.runtime.extension<_Beacon>();
    expect(beacon, isNotNull);
    expect(page.runtime.blocksPageCache, isFalse);
    page.run('new Beacon()');
    expect(page.runtime.blocksPageCache, isTrue);
  });

  test('a page feature-tests an absent API and takes its fallback', () {
    final page = DomHarness(
      '<p id="out"></p><script>'
      "document.getElementById('out').textContent = "
      "typeof Beacon === 'function' ? 'beacon' : 'fallback';"
      '</script>',
    ).load();
    expect(page.arena.textContent(page.byId('out')), 'fallback');
  });
}
