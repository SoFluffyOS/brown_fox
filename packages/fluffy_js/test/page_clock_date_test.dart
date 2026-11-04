import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('Date follows the clock the host runs the page on, as '
      'performance.now() does', () {
    final dom = DomHarness('<html><body></body></html>');
    dom.run('globalThis.d0 = Date.now(); globalThis.p0 = performance.now();');
    dom.advance(1500);
    expect(
      dom.show(
        'result = [Date.now() - d0, Math.round(performance.now() - p0), '
        'new Date().getTime() - d0].join()',
      ),
      "'1500,1500,1500'",
    );
  });
}
