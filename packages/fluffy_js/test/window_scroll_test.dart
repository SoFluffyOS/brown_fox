import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('scrollX and pageXOffset read how far the page is scrolled across', () {
    final dom = DomHarness('<html><body></body></html>').load();
    expect('${dom.run('result = [scrollX, pageXOffset].join();')}', '0,0');
    dom.environment.scrollX = -30;
    expect('${dom.run('result = [scrollX, pageXOffset].join();')}', '-30,-30');
  });
}
