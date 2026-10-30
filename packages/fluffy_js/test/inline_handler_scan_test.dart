import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// A page of [depth] nested boxes holding [perLevel] spans each, with an
/// inline click handler on the innermost box.
String deepPage(int depth, int perLevel) {
  final open = StringBuffer();
  for (var level = 0; level < depth; level++) {
    open.write('<div>');
    for (var span = 0; span < perLevel; span++) {
      open.write('<span title="s"></span>');
    }
  }
  open.write('<p id="deep" onclick="result = 7"></p>');
  for (var level = 0; level < depth; level++) {
    open.write('</div>');
  }
  return '<body>$open</body>';
}

void main() {
  group('inline event handler attributes', () {
    test('are found anywhere in a deep page', () {
      final dom = DomHarness(deepPage(60, 3)).load();
      expect(dom.show('document.getElementById("deep").click(); result'), '7');
    });

    test('are found on the root and on every kind of element', () {
      final dom = DomHarness(
        '<body onload="result = (result || 0) + 1">'
        '<svg><g id="g" onclick="result = 5"></g></svg>'
        '<table><tr><td id="c" onclick="result = 6"></td></tr></table>'
        '</body>',
      ).load();
      expect(
        dom.show(
          'result = 0; document.getElementById("g")'
          '.dispatchEvent(new Event("click")); result',
        ),
        '5',
      );
      expect(dom.show('document.getElementById("c").click(); result'), '6');
    });
  });
}
