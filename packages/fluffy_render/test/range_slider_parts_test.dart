import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A range input is as tall as its track's margin box: a track the page
// gives a height through `::-webkit-slider-runnable-track` is that tall,
// one without holds its thumb's margin box. The theme keeps a thumb 16px
// tall while the input or the thumb keeps its native look; one the page
// styles with `appearance: none` takes its own height. A list of options
// keeps the input at least 22px tall (openprops' palette and shadow
// sliders, 4.28px tracks). The sizes are headless Chrome's.
void main() {
  test('a range input is as tall as its styled track', () {
    final doc = layoutHtml(
      '<!DOCTYPE html>'
      '<input id="a" type="range" class="n">'
      '<input id="b" type="range" class="n t4">'
      '<input id="c" type="range" class="t4">'
      '<input id="d" type="range" class="n th30">'
      '<input id="e" type="range" class="th30">'
      '<input id="f" type="range" class="n t20 th30">'
      '<input id="g" type="range" class="n lift">'
      '<input id="h" type="range" class="n boxed">'
      '<input id="i" type="range" class="n t4" list="dl">'
      '<input id="j" type="range" class="n th30" list="dl">'
      '<datalist id="dl"><option value="10"></datalist>',
      css:
          'body { margin: 0 } input { display: block; margin: 0 }'
          '.n { appearance: none }'
          '.t4::-webkit-slider-runnable-track { height: 4px }'
          '.t20::-webkit-slider-runnable-track { height: 20px }'
          '.th30::-webkit-slider-thumb { appearance: none; height: 30px }'
          '.lift::-webkit-slider-thumb {'
          ' appearance: none; height: 30px; margin-top: -13px }'
          '.boxed::-webkit-slider-runnable-track {'
          ' height: 6px; padding: 2px; border: 3px solid }',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'])
          doc.boxOf(id).height,
      ],
      [16, 4, 4, 30, 16, 20, 17, 10, 22, 30],
    );
  });
}
