import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline grid stands on the baseline of the first item, in grid order, of
// its first row that holds one, as Chrome lines it up, not on its bottom
// edge. A 5px square on the baseline after each grid shows where that
// baseline is; the offsets and line heights are headless Chrome's.
void main() {
  const css =
      '.d { font-size: 0; line-height: 0 } '
      '.g { display: inline-grid; padding-bottom: 10px } '
      '.i10 { display: inline-block; width: 10px; height: 10px } '
      '.i20 { display: inline-block; width: 10px; height: 20px } '
      '.m { display: inline-block; width: 5px; height: 5px }';

  (double, double) measure(String inside) {
    final doc = layoutHtml(
      '<div class="d" id="d">$inside<span class="m" id="m"></span></div>',
      css: css,
    );
    final line = doc.boxOf('d');
    return (doc.boxOf('m').y - line.y, line.height);
  }

  test('its first item gives the baseline', () {
    expect(
      measure('<span class="g"><div><span class="i10"></span></div></span>'),
      (5, 20),
    );
  });

  test('the first row that holds an item gives it', () {
    expect(
      measure(
        '<span class="g" style="grid-template-rows:10px 10px">'
        '<div style="grid-row:2"><span class="i10"></span></div></span>',
      ),
      (15, 30),
    );
  });

  test('the item placed first across the row gives it, whatever the '
      'document order', () {
    expect(
      measure(
        '<span class="g" style="grid-template-columns:auto auto;'
        'align-items:start">'
        '<div style="grid-column:2"><span class="i20"></span></div>'
        '<div style="grid-column:1;grid-row:1"><span class="i10"></span>'
        '</div></span>',
      ),
      (5, 30),
    );
  });

  test('an item centred in its row gives it where it stands', () {
    expect(
      measure(
        '<span class="g" style="align-items:center;grid-template-rows:30px">'
        '<div><span class="i10"></span></div></span>',
      ),
      (15, 40),
    );
  });

  test('a grid with no item stands on its bottom edge', () {
    expect(measure('<span class="g"></span>'), (5, 10));
  });
}
