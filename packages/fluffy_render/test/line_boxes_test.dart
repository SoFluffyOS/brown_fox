import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lines stacked as Chrome stacks them, in Ahem: at 10px, 8 above the
/// baseline and 2 below, a 10px line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each line of a fractional line height is drawn on the pixel its '
      'baseline rounds to', () async {
    // 15px Ahem is 12 + 3; a 22.5px line puts 3 of the leading above, so
    // baselines stand at 15, 37.5 and 60 and are drawn at 15, 38 and 60.
    final document = layoutHtml(
      '<!DOCTYPE html><p style="margin:0;font:15px/22.5px Ahem;width:45px">'
      'aaa bbb ccc</p>',
      width: 100,
      height: 100,
    );
    final pixels = await renderPixels(document, width: 100, height: 100);
    bool inked(int y) => pixels.at(5, y) != 0xFFFFFFFF;
    expect(
      [inked(2), inked(3), inked(17), inked(18)],
      [false, true, true, false],
    );
    expect(
      [inked(25), inked(26), inked(40), inked(41)],
      [false, true, true, false],
    );
    expect(
      [inked(47), inked(48), inked(62), inked(63)],
      [false, true, true, false],
    );
  });

  test('an inline block stands on the baseline of its last line', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0">x<span '
      'style="display:inline-block">a<br>b</span><img id="i" width="1" '
      'height="1"></p>',
    );
    // Its last baseline is 18 down: the line's baseline moves there.
    expect(document.boxOf('i').y, 17);
    expect(document.boxOf('p').height, 20);
  });

  test('an inline block that clips its overflow stands on its bottom '
      'margin edge', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0">x<span '
      'style="display:inline-block;overflow:hidden">a<br>b</span><img '
      'id="i" width="1" height="1"></p>',
    );
    expect(document.boxOf('i').y, 19);
    expect(document.boxOf('p').height, 22);
  });

  test('vertical-align: top and bottom put a box against the line box', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0">x<span '
      'style="display:inline-block;height:30px;width:5px"></span>'
      '<img id="t" width="5" height="5" style="vertical-align:top">'
      '<img id="b" width="5" height="5" style="vertical-align:bottom"></p>',
    );
    expect(document.boxOf('p').height, 32);
    expect(document.boxOf('t').y, 0);
    expect(document.boxOf('b').y, 27);
  });

  test('vertical-align: text-top and text-bottom put a box against the '
      "parent's text", () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0">x'
      '<img id="t" width="5" height="20" style="vertical-align:text-top">'
      '<img id="b" width="5" height="20" style="vertical-align:text-bottom">'
      '</p>',
    );
    // The bottom one reaches 18 above the baseline, the top one 12 below.
    expect(document.boxOf('p').height, 30);
    expect(document.boxOf('t').y, 10);
    expect(document.boxOf('b').y, 0);
  });

  test('a checkbox of any height stands on the bottom of its border box', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0"><input id="big" '
      'type="checkbox" style="width:30px;height:30px;margin:0"><input '
      'id="small" type="checkbox" style="margin:0"></p>',
    );
    final big = document.boxOf('big');
    final small = document.boxOf('small');
    expect(small.y + small.height, big.y + big.height);
    expect(big.y, 0);
  });

  test('a length in vertical-align moves an image off the baseline', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0">x<img id="i" width="5" '
      'height="5" style="vertical-align:-3px"></p>',
    );
    expect(document.boxOf('p').height, 11);
    expect(document.boxOf('i').y, 6);
  });

  test('a span centred with vertical-align: middle reads the box of its '
      'text, not of its line', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p id="p" style="margin:0;line-height:30px">x'
      '<span id="s" style="vertical-align:middle">y</span></p>',
    );
    final rects = ClientRects(document.layout).of(document.byId('s'));
    expect(rects, hasLength(1));
    expect(rects.single.height, 10);
  });

  test('an inline box centred with vertical-align: middle moves its box in '
      'the line, its text too for script', () {
    // A 5px span on 20px lines is 11 above and 9 below; middle moves its
    // centre, 1 above the baseline, to half the 8px x-height: 3 up.
    final document = layoutHtml(
      '<!DOCTYPE html><p id="m" style="margin:0;line-height:20px">x<span '
      'id="s" style="font-size:5px;vertical-align:middle;background:#eee">'
      'y</span></p><p id="b" style="margin:0;line-height:20px">x<span '
      'style="font-size:5px;background:#eee">y</span></p>',
    );
    expect(document.boxOf('m').height, 21);
    expect(document.boxOf('b').height, 22);
    // The baseline is 14 down; the span's text, 4 above and 1 below it,
    // stands 3 higher.
    final rects = ClientRects(document.layout).of(document.byId('s'));
    expect(rects.single.top, 14 - 4 - 3);
  });

  test('the text of an inline box centred with vertical-align: middle is '
      'drawn with its box', () async {
    // As above: the span's 5px glyph stands 3 above the line's baseline at
    // 14, from 7 to 12, on its box's background.
    final document = layoutHtml(
      '<!DOCTYPE html><p style="margin:0;line-height:20px">x<span '
      'style="font-size:5px;vertical-align:middle;background:#0f0">'
      'y</span></p>',
      width: 40,
      height: 30,
    );
    final pixels = await renderPixels(document, width: 40, height: 30);
    bool black(int y) => pixels.at(12, y) == 0xFF000000;
    expect(
      [black(6), black(7), black(11), black(12)],
      [false, true, true, false],
    );
  });

  test('text in an inline box aligned to the top of the line still breaks '
      'between its words in a shrink-to-fit box', () {
    final document = layoutHtml(
      '<!DOCTYPE html><table id="t" style="width:60px;border-spacing:0">'
      '<tr><td id="c" style="padding:0;font:10px/10px Ahem">'
      '<span style="vertical-align:top">aaa bbb ccc ddd</span></td></tr>'
      '</table><div id="f" style="float:left;width:min-content;'
      'font:10px/10px Ahem"><span style="vertical-align:top">aaa bbb'
      '</span></div>',
      width: 400,
      height: 200,
    );
    expect(document.boxOf('t').width, 60);
    expect(document.boxOf('c').height, 40);
    expect(document.boxOf('f').width, 30);
  });
}
