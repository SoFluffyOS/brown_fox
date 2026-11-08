import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolutely positioned box that was inline, with no insets and nothing
// else on its line, stands where an empty line would put it: at the right
// under text-align: right, in the middle under center, as Chrome places it
// (recipetineats' screen-reader search label, 285px left of Chrome's). One
// that was a block stays at the start. The positions are headless Chrome's.
void main() {
  double xOf(String block, String box) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="position:relative;width:300px;height:40px;'
      '$block">$box</div>',
      css:
          'body { margin: 0 } '
          '.sr { position: absolute; width: 1px; height: 1px }',
    );
    return doc.boxOf('a').x;
  }

  test('text-align: right', () {
    expect(xOf('text-align:right', '<label id="a" class="sr">x</label>'), 300);
  });

  test('text-align: right beside a float', () {
    expect(
      xOf(
        'text-align:right',
        '<label id="a" class="sr">x</label>'
            '<div style="float:left;width:100px;height:30px"></div>',
      ),
      300,
    );
  });

  test('text-align: center', () {
    expect(xOf('text-align:center', '<span id="a" class="sr">x</span>'), 150);
  });

  test('a block stays at the start', () {
    expect(
      xOf('text-align:right', '<div id="a" class="sr">x</div>'),
      0,
    );
  });
}
