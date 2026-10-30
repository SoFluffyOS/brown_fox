import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('built-in accessors are named get and set with their property', () {
    final dom = DomHarness('<body></body>');
    expect(
      dom.show(
        'var o = document;'
        'while (!Object.getOwnPropertyDescriptor(o, "title")) {'
        '  o = Object.getPrototypeOf(o);'
        '}'
        'var d = Object.getOwnPropertyDescriptor(o, "title");'
        'result = d.get.name + "|" + d.set.name + "|" + d.set.length;',
      ),
      "'get title|set title|1'",
    );
  });
}
