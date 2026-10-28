import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  group('inline style writes', () {
    const page =
        '<html><body><div id="a" style="color: red"></div></body></html>';

    test('see changes made to the attribute in between', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          '''
          const el = document.getElementById('a');
          el.style.width = '1px';
          el.setAttribute('style', 'margin: 0');
          el.style.height = '2px';
          const first = el.getAttribute('style');
          el.style.cssText = 'top: 3px';
          el.style.left = '4px';
          result = [first, el.getAttribute('style'), el.style.top, el.style.color].join('|');''',
        ),
        // A zero length is written with its unit, as Chrome writes it.
        'margin: 0px; height: 2px;|top: 3px; left: 4px;|3px|',
      );
    });

    test('replace, remove and keep order like before', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          '''
          const el = document.getElementById('a');
          el.style.width = '1px'; el.style.color = 'blue'; el.style.width = '2px';
          el.style.removeProperty('color');
          el.style.setProperty('margin', '1px', 'important');
          result = [el.getAttribute('style'), el.style.length, el.style.getPropertyPriority('margin')].join('|');''',
        ),
        'width: 2px; margin: 1px !important;|5|important',
      );
    });

    test('long blocks serialize completely', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          '''
          const el = document.getElementById('a');
          el.style.cssText = '';
          for (let i = 0; i < 30; i++) el.style.setProperty('--v' + i, String(i));
          const text = el.getAttribute('style');
          result = [text.split(';').length, text.startsWith('--v0: 0; --v1: 1'), text.endsWith('--v29: 29;')].join();''',
        ),
        '31,true,true',
      );
    });
  });
}
