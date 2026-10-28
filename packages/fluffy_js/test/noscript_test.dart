import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('noscript holds its markup as one text node and writes it back '
      'unescaped, as with scripting on', () {
    final result =
        DomHarness(
          '<html><body><noscript><img src="a.png"></noscript></body></html>',
        ).show('''
      const n = document.querySelector('noscript');
      result = [n.childNodes.length, n.innerHTML, n.textContent].join('|');
    ''');
    expect(result, '\'1|<img src="a.png">|<img src="a.png">\'');
  });
}
