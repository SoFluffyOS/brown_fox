import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Boxes in a row that has cells, and that are no cells themselves, stand
// in one anonymous cell for each run of them, as CSS 2 wraps them
// (numbers from headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a run of blocks shares one cell, one under the other', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      '.r{display:table-row}.c{display:table-cell}'
      'b{display:block;width:20px;height:10px}'
      '.t{display:table;border-spacing:2px}</style><body>'
      '<div class="t" id="t"><div class="r"><div class="c">'
      '<b style="height:30px"></b></div><div id="m1"><b></b></div>'
      '<div id="m2" style="margin:3px 0"><b style="width:40px"></b></div>'
      '<div class="c" id="c2"><b id="c2b"></b></div></div></div>',
    );
    expect(doc.rect('t'), [0, 0, 88, 34]);
    expect(doc.rect('m1'), [24, 6, 40, 10]);
    expect(doc.rect('m2'), [24, 19, 40, 10]);
    expect(doc.rect('c2'), [66, 2, 20, 30]);
    expect(doc.rect('c2b'), [66, 22, 20, 10]);
  });
}
