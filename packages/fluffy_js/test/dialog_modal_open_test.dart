import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page = '''
<html><body>
<button id="b">page</button>
<dialog id="d"><button id="in">in</button></dialog>
</body></html>
''';

DomHarness _load() {
  final harness = DomHarness(_page)..load();
  harness.run(
    'window.d = document.getElementById("d");'
    'window.out = [];'
    '["beforetoggle", "close", "cancel"].forEach(n => d.addEventListener(n, '
    'e => out.push(n + (e.newState ? ":" + e.oldState + ">" + e.newState : ""))));',
  );
  return harness;
}

void main() {
  test('a modal dialog that loses its open attribute is still modal', () {
    final h = _load();
    h.run('d.showModal(); d.removeAttribute("open");');
    expect(
      h.show('result = [d.open, d.matches(":modal")]'),
      '[ false, true ]',
    );
    expect(h.arena.isInert(h.byId('b')), isTrue);
  });

  test('closing it does nothing, as it is not open', () {
    final h = _load();
    h.run(
      'd.showModal(); d.removeAttribute("open"); out.length = 0; d.close();',
    );
    expect(
      h.show('result = [d.matches(":modal"), out.join()]'),
      "[ true, '' ]",
    );
  });

  test('it opens again as a modal, and open comes back with the block', () {
    final h = _load();
    h.run('d.showModal(); d.removeAttribute("open"); out.length = 0;');
    h.run('d.showModal();');
    expect(
      h.show('result = [d.open, d.matches(":modal"), out.join()]'),
      "[ true, true, 'beforetoggle:closed>open' ]",
    );
    h.run('d.removeAttribute("open"); d.setAttribute("open", ""); d.close();');
    expect(
      h.show('result = [d.open, d.matches(":modal")]'),
      '[ false, false ]',
    );
    expect(h.arena.isInert(h.byId('b')), isFalse);
  });

  test('taking the dialog out of the document ends it', () {
    final h = _load();
    h.run(
      'd.showModal(); d.removeAttribute("open"); d.remove();'
      'document.body.appendChild(d);',
    );
    expect(
      h.show('result = [d.open, d.matches(":modal")]'),
      '[ false, false ]',
    );
  });
}
