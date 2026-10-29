import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('scrollX and pageXOffset read how far the page is scrolled across', () {
    final dom = DomHarness('<html><body></body></html>').load();
    expect('${dom.run('result = [scrollX, pageXOffset].join();')}', '0,0');
    dom.environment.scrollX = -30;
    expect('${dom.run('result = [scrollX, pageXOffset].join();')}', '-30,-30');
  });

  test('scrollTo, scrollBy and scrollLeft move the page across', () {
    final dom = DomHarness(
      '<!doctype html><html><body></body></html>',
    ).load();
    dom.run('window.scrollTo(40, 0);');
    expect(dom.environment.scrollX, 40);
    dom.run('window.scrollBy(10, 0);');
    expect(dom.environment.scrollX, 50);
    dom.run('window.scrollTo({left: 7});');
    expect(dom.environment.scrollX, 7);
    dom.run('document.documentElement.scrollLeft = 12;');
    expect(dom.environment.scrollX, 12);
    expect(dom.run('result = document.documentElement.scrollLeft;'), 12);
    dom.run('document.documentElement.scrollBy(3, 0);');
    expect(dom.environment.scrollX, 15);
  });

  test('in standards mode the body does not scroll the page', () {
    final dom = DomHarness('<!doctype html><html><body></body></html>').load();
    dom.run('document.body.scrollLeft = 12;');
    expect(dom.environment.scrollX, 0);
    expect(dom.run('result = document.body.scrollLeft;'), 0);
  });

  test('in quirks mode the body scrolls the page, the root does not', () {
    final dom = DomHarness('<html><body></body></html>').load();
    dom.run('document.documentElement.scrollLeft = 5;');
    expect(dom.environment.scrollX, 0);
    dom.run('document.body.scrollLeft = 12;');
    expect(dom.environment.scrollX, 12);
    expect(dom.run('result = document.body.scrollLeft;'), 12);
    expect(dom.run('result = document.documentElement.scrollLeft;'), 0);
    expect(
      dom.run('result = document.scrollingElement === document.body;'),
      true,
    );
  });
}
