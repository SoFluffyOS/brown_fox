import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('devicePixelRatio is the density the host reports', () {
    final dom = DomHarness('<p>x</p>');
    expect(dom.run('result = devicePixelRatio;'), 1);
    dom.runtime.setDevicePixelRatio(2);
    expect(dom.run('result = window.devicePixelRatio;'), 2);
    dom.runtime.setDevicePixelRatio(0);
    expect(dom.run('result = devicePixelRatio;'), 2);
  });
}
