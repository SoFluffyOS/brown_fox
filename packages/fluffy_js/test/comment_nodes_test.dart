import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) =>
    DomHarness('<html><body></body></html>').show(source);

void main() {
  group('comment nodes', () {
    test('cloning keeps comments as comments with their data', () {
      expect(
        eval('''
          const t = document.createElement('template');
          t.innerHTML = '<p><!--a-->x<!--b--></p>';
          const copy = document.importNode(t.content, true);
          const p = copy.firstChild;
          result = [p.childNodes.length, p.firstChild.nodeType,
            p.firstChild.data, p.lastChild.data, p.innerHTML].join('|');
        '''),
        "'3|8|a|b|<!--a-->x<!--b-->'",
      );
    });

    test('comments made by script serialize with their text', () {
      expect(
        eval('''
          const d = document.createElement('div');
          d.appendChild(document.createComment(' hi '));
          result = d.innerHTML;
        '''),
        "'<!-- hi -->'",
      );
    });

    test(
      'markup like <?x> parses as a comment, as template libraries expect',
      () {
        expect(
          eval('''
          const d = document.createElement('div');
          d.innerHTML = '<p><?lit\$1\$>x<?lit\$1\$></p>';
          const first = d.firstChild.firstChild;
          result = [first.nodeType, first.data, d.firstChild.childNodes.length].join('|');
        '''),
          "'8|?lit\$1\$|3'",
        );
      },
    );
  });
}
