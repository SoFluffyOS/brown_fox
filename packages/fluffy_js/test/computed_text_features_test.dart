import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from headless Chrome.
void main() {
  test('text-wrap reads back from its two longhands', () {
    final dom = DomHarness('<div id=b>x</div>');
    final shown = dom.run(r'''
      const b = document.getElementById('b');
      const read = (v) => {
        b.style.textWrap = '';
        b.style.textWrap = v;
        return getComputedStyle(b).textWrap;
      };
      var result = [
        getComputedStyle(b).textWrap,
        ...['balance', 'nowrap', 'nowrap balance', 'wrap stable', 'auto'].map(read),
      ].join('|');
      b.style.textWrap = '';
      b.style.whiteSpace = 'nowrap';
      result += '|' + getComputedStyle(b).textWrap;
    ''');
    expect(shown, 'wrap|balance|nowrap|nowrap balance|stable|wrap|nowrap');
  });

  test('font-feature-settings computes to its features by tag, '
      'each once', () {
    final dom = DomHarness(
      '<div id=b>x</div>'
      "<div style=\"font-feature-settings:'tnum'\"><span id=c>y</span></div>",
    );
    final shown = dom.run(r'''
      const b = document.getElementById('b');
      const read = (v) => {
        b.style.fontFeatureSettings = '';
        b.style.fontFeatureSettings = v;
        return getComputedStyle(b).fontFeatureSettings;
      };
      var result = [
        getComputedStyle(b).fontFeatureSettings,
        ...["'liga' 0", '"liga" on', '"liga" off', '"liga" 2',
          "'tnum', 'smcp' 0", '"liga" 0, "liga" 1', '"liga" -1',
          'liga', '"lig" 1', '"liga" 1.5'].map(read),
        getComputedStyle(document.getElementById('c')).fontFeatureSettings,
      ].join('|');
    ''');
    expect(
      shown,
      'normal|"liga" 0|"liga"|"liga" 0|"liga" 2|"smcp" 0, "tnum"|"liga"|'
      '"liga" -1|normal|normal|normal|"tnum"',
    );
  });
}
