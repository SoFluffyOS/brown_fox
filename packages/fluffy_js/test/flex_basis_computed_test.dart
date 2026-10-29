import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Read from Chrome 155: `flex: 2` has a basis of `0%`, not of `0px`, and a
// percentage with a length added keeps both.
void main() {
  test('getComputedStyle keeps the percent of a flex basis', () {
    final dom = DomHarness('<div id="box"></div>');
    final shown = dom.run('''
      const box = document.getElementById('box');
      const rows = [['flex', '2'], ['flex', '1 1 0%'], ['flex', '1 1 0'],
        ['flex', '1 1 0px'], ['flex', '1 2'], ['flex', '2 3 10%'],
        ['flex', 'auto'], ['flex-basis', '0%'], ['flex-basis', '0'],
        ['flex-basis', 'calc(10% + 5px)']];
      result = rows.map(([p, v]) => {
        box.style.cssText = p + ':' + v;
        const s = getComputedStyle(box);
        return s.flexGrow + ' ' + s.flexShrink + ' ' + s.flexBasis;
      }).join(',');
    ''');
    expect(
      shown,
      '2 1 0%,1 1 0%,1 1 0px,1 1 0px,1 2 0%,2 3 10%,1 1 auto,0 1 0%,0 1 0px,'
      '0 1 calc(10% + 5px)',
    );
  });
}
