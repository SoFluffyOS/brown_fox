import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A textarea in a baseline-aligned flex or grid row stands on its first
// line, below its border and top padding, as Chrome aligns it (probe t1101);
// on a line of text it keeps standing on its bottom edge. Ahem's baseline is
// 8px down a 10px line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'textarea { margin: 0; font: 10px/10px Ahem; padding: 2px;'
      ' border: 1px solid }'
      ' .m { display: inline-block; width: 4px; height: 4px }';

  /// How far below the top of textarea `#t` the baseline its row stands
  /// on is: the bottom of the 4px box `#m` beside it.
  double baselineBelow(String html) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:20px/20px Ahem">$html',
      css: css,
    );
    return doc.boxOf('m').y + 4 - doc.boxOf('t').y;
  }

  test('a baseline flex row stands a textarea on its first line', () {
    expect(
      baselineBelow(
        '<div style="display:flex;align-items:baseline"><span class="m" '
        'id="m"></span><textarea id="t" rows="4"></textarea></div>',
      ),
      closeTo(1 + 2 + 8, 0.5),
    );
  });

  test('its top padding comes before the line, in a grid row too', () {
    expect(
      baselineBelow(
        '<div style="display:grid;grid-template-columns:auto auto;'
        'align-items:baseline"><span class="m" id="m"></span><textarea '
        'id="t" style="padding-top:12px;height:80px"></textarea></div>',
      ),
      closeTo(1 + 12 + 8, 0.5),
    );
  });

  test('on a line of text a textarea stands on its bottom edge', () {
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><textarea id="t">'
        '</textarea></div>',
      ),
      closeTo(2 * 10 + 4 + 2, 0.5),
    );
  });
}
