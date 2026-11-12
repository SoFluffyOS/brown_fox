import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The first legend of a fieldset that is neither floated nor absolutely
/// positioned stands in the fieldset's top border, as wide as its text,
/// and the fieldset's content starts below it, as Chrome lays it out
/// (checked with tool/geometry.sh, probe pages t855 and t858). Ahem at
/// 10px: a fieldset's padding is 3.5px above, 7.5px beside, 6.25px below.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the legend stands in the top border, as wide as its text', () {
    final page = layoutHtml(
      '<fieldset id="f"><legend id="l">Legend</legend>'
      '<div id="d">x</div></fieldset>',
    );
    final legend = page.boxOf('l');
    expect(
      (legend.x, legend.y, legend.width, legend.height),
      (
        11.5,
        0,
        64,
        10,
      ),
    );
    expect(page.boxOf('d').y, 13.5);
    expect(page.boxOf('f').height, 31.75);
  });

  test('auto margins and right to left place it along the border', () {
    final page = layoutHtml(
      '<fieldset><legend id="a" style="margin-left:auto">Legend</legend>'
      '</fieldset><fieldset><legend id="b" style="margin:auto">Legend'
      '</legend></fieldset><fieldset dir="rtl"><legend id="c">Legend'
      '</legend></fieldset>',
    );
    expect(page.boxOf('a').x, 324.5);
    expect(page.boxOf('b').x, 168);
    expect(page.boxOf('c').x, 324.5);
  });

  test('its room comes out of a set height', () {
    final page = layoutHtml(
      '<fieldset id="f" style="height:100px"><legend>L</legend>'
      '<div id="d" style="height:100%"></div></fieldset>',
    );
    expect(page.boxOf('d').height, 92);
    expect(page.boxOf('f').height, 113.75);
  });

  test('a thick border, margins, floated and later legends', () {
    final page = layoutHtml(
      '<fieldset id="f" style="border-top-width:30px"><legend id="l">L'
      '</legend><div id="d">x</div></fieldset>'
      '<fieldset id="g"><legend style="float:right">F</legend>'
      '<div id="e">x</div><legend id="m" style="margin:10px 0 6px">L'
      '</legend></fieldset>',
    );
    final top = page.boxOf('g').y;
    expect(page.boxOf('l').y, 10);
    expect(page.boxOf('d').y, 33.5);
    expect(page.boxOf('f').height, 51.75);
    expect(page.boxOf('m').y, top);
    expect(page.boxOf('e').y, top + 19.5);
  });
}
