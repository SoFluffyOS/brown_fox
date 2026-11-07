import 'dart:math' as math;
import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

final _ahem = FontResolver(
  sansSerif: 'Ahem',
  monospace: 'Ahem',
  serif: 'Ahem',
);

/// Every picture is red on its left half and blue on its right.
final class _Halves extends ReplacedSizes {
  _Halves() : _svg = SvgImage.parse(_source, fonts: _ahem.svg);

  static const _source =
      '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
      'viewBox="0 0 100 100" preserveAspectRatio="none"><rect width="50" height="100" fill="#ff0000"/>'
      '<rect x="50" width="50" height="100" fill="#0000ff"/></svg>';

  final SvgImage? _svg;

  @override
  Size? imageSize(int node) => const Size(100, 100);

  @override
  SvgImage? svgImage(int node) => _svg;
}

/// Vertical writing modes in Ahem at 10px: a glyph is a 10px square on a
/// 10px line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const twoWords =
      '<span id="r" style="color:#f00">ab</span> '
      '<span id="b" style="color:#00f">de</span>';

  test('a vertical-rl box is as tall as its line and as wide as its lines '
      'stack', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">abc def'
      '</div><div id="after">x</div>',
    );
    // Seven glyphs on one line, as the room the viewport gives allows.
    expect(document.rect('v'), [0, 0, 10, 70]);
    expect(document.boxOf('after').y, 70);
  });

  test('vertical-rl lines run down and stack from the right', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'height:20px">$twoWords</div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v'), [0, 0, 20, 20]);
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(15, 5), red);
    expect(pixels.at(15, 15), red);
    expect(pixels.at(5, 5), blue);
    expect(pixels.at(25, 5), 0xFFFFFFFF);
  });

  test('sideways-lr lines run up and stack from the left', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:sideways-lr;'
      'height:20px">$twoWords</div>',
      width: 100,
      height: 100,
    );
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(5, 15), red);
    expect(pixels.at(5, 5), red);
    expect(pixels.at(15, 15), blue);
  });

  test('vertical-lr lines run down and stack from the left', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-lr;'
      'height:20px">$twoWords</div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v'), [0, 0, 20, 20]);
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(5, 5), red);
    expect(pixels.at(5, 15), red);
    expect(pixels.at(15, 5), blue);
    expect(pixels.at(25, 5), 0xFFFFFFFF);
  });

  test('a cell of a vertical table whose borders collapse takes half of '
      'each border, as across', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="writing-mode:vertical-rl;height:100px;'
      'font:10px/10px Ahem"><table style="border-collapse:collapse"><tr>'
      '<td id="c" style="border:2px solid;padding:3px">ab</td>'
      '<td style="border:2px solid;padding:3px">c</td></tr></table></div>',
    );
    final rect = ClientRects(document.layout).of(document.byId('c')).single;
    expect([rect.width, rect.height], [18, 28]);
  });

  test('a cell writing down in a table writing across lays its lines out '
      'down, as wide as they stack', () {
    final document = layoutHtml(
      '<!DOCTYPE html><table style="font:10px/10px Ahem;border-spacing:0">'
      '<tr><td id="o" style="writing-mode:vertical-rl;padding:0">abc</td>'
      '<td id="p" style="padding:0">x</td></tr></table>',
    );
    expect(document.rect('o').sublist(2), [10, 30]);
    expect(document.rect('p')[3], 30);
  });

  test('a table writing down in a page writing across is as tall as its '
      'turned columns need, its width taken as its block size', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="width:300px"><table id="t" style="'
      'writing-mode:vertical-rl;width:100%;border-spacing:0;'
      'font:10px/10px Ahem"><tr><td id="a" style="padding:0">x</td>'
      '<td style="padding:0">yy</td></tr></table></div><p id="after">x</p>',
    );
    final rects = ClientRects(document.layout);
    final table = rects.of(document.byId('t')).single;
    expect([table.width, table.height], [300, 30]);
    final cell = rects.of(document.byId('a')).single;
    expect([cell.width, cell.height], [300, 10]);
  });

  test('a vertical-rl flex container lays its items down its lines', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="f" style="display:flex;writing-mode:'
      'vertical-rl;height:100px;font:10px/10px Ahem"><div id="a">ab</div>'
      '<div id="b">cde</div></div><div id="after">x</div>',
    );
    expect(document.rect('f'), [0, 0, 10, 100]);
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('a')).single, [0, 0, 10, 20]);
    _near(rects.of(document.byId('b')).single, [0, 20, 10, 30]);
    expect(document.boxOf('after').y, 100);
  });

  test('a vertical-lr flex column stacks its items from the left', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="f" style="display:flex;flex-direction:column;'
      'writing-mode:vertical-lr;height:100px;font:10px/10px Ahem">'
      '<div id="a">ab</div><div id="b">cde</div></div>',
    );
    expect(document.rect('f'), [0, 0, 20, 100]);
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('a')).single, [0, 0, 10, 100]);
    _near(rects.of(document.byId('b')).single, [10, 0, 10, 100]);
  });

  test('a vertical-rl grid lays its columns down its lines', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="g" style="display:grid;writing-mode:'
      'vertical-rl;height:100px;grid-template-columns:30px 30px;'
      'font:10px/10px Ahem"><div id="a">ab</div><div id="b">c</div></div>',
    );
    expect(document.rect('g'), [0, 0, 10, 100]);
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('a')).single, [0, 0, 10, 30]);
    _near(rects.of(document.byId('b')).single, [0, 30, 10, 30]);
  });

  test('a box written down in a block of definite height wraps its lines '
      'at that height, in block flow and as a flex item', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="height:30px"><p id="p" style="margin:0;'
      'writing-mode:vertical-rl;font:10px/10px Ahem">aaa bbb ccc</p></div>'
      '<div style="display:flex;height:30px"><p id="q" style="margin:0;'
      'writing-mode:vertical-rl;font:10px/10px Ahem">aaa bbb ccc</p></div>',
    );
    expect(document.rect('p'), [0, 0, 30, 30]);
    expect(document.rect('q'), [0, 30, 30, 30]);
  });

  test('vertical-lr blocks stack from the left with their sides as '
      'written, and script and the pointer find their lines', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-lr;'
      'height:20px;margin-left:30px;padding:0 1px 0 3px">'
      '<p id="p" style="margin:0 2px 0 0">$twoWords</p>'
      '<p id="q" style="margin:0;border-left:4px solid">x</p></div>',
    );
    expect(document.rect('v'), [30, 0, 40, 20]);
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('p')).single, [33, 0, 20, 20]);
    _near(rects.of(document.byId('q')).single, [55, 0, 14, 20]);
    _near(rects.of(document.byId('r')).single, [33, 0, 10, 20]);
    _near(rects.of(document.byId('b')).single, [43, 0, 10, 20]);
    final hits = HitTester(document.layout);
    expect(hits.hitTest(38, 5), document.byId('r'));
    expect(hits.hitTest(48, 15), document.byId('b'));
  });

  test('text-orientation: upright stands each glyph up in its cell', () async {
    // Ahem's p fills the em below the baseline: upright, a bar across the
    // bottom of its cell; turned with the line, a bar down its left side.
    Future<Pixels> render(String orientation) {
      final document = layoutHtml(
        '<!DOCTYPE html><div style="writing-mode:vertical-rl;'
        'text-orientation:$orientation;color:#f00">pp</div>',
        width: 100,
        height: 100,
      );
      return renderPixels(document, width: 100, height: 100);
    }

    final upright = await render('upright');
    expect(upright.at(5, 9), red);
    expect(upright.at(5, 19), red);
    expect(upright.at(5, 4), 0xFFFFFFFF);
    expect(upright.at(1, 4), 0xFFFFFFFF);
    final sideways = await render('mixed');
    expect(sideways.at(1, 5), red);
    expect(sideways.at(5, 9), 0xFFFFFFFF);
  });

  test('CJK, kana and their punctuation stand upright, Latin does not', () {
    for (final upright in [0x65E5, 0x3042, 0x30A2, 0x3002, 0x300C, 0xAC00]) {
      expect(UprightText.uprightByDefault(upright), isTrue);
      expect(UprightText.fillsEm(upright), isTrue);
    }
    for (final sideways in [0x41, 0x61, 0x31, 0x20, 0x2D, 0x3B1]) {
      expect(UprightText.uprightByDefault(sideways), isFalse);
    }
    expect(UprightText.uprightByDefault(0xA9), isTrue);
    expect(UprightText.fillsEm(0xA9), isFalse);
  });

  test('text-combine-upright sets its text in the room of one glyph', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'color:#f00">a<span id="s" style="text-combine-upright:all">12</span>'
      '</div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v'), [0, 0, 10, 20]);
    _near(ClientRects(document.layout).of(document.byId('s')).single, [
      0,
      10,
      10,
      10,
    ]);
    // Two Ahem squares squeezed across into one, standing in the second.
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(2, 15), red);
    expect(pixels.at(8, 15), red);
    expect(pixels.at(5, 25), 0xFFFFFFFF);
  });

  test('the text of text-combine-upright reports the width its glyphs have '
      'across, centred on the line, as Chrome does', () {
    // Two Ahem squares are 20px wide, which no narrower form of the font
    // lessens: the box is as thick as 1.1 em, 11px, not as the 10px line.
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">a'
      '<span id="s" style="text-combine-upright:all">12</span>'
      '<span id="t" style="text-combine-upright:all">1</span></div>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout);
    final arena = document.layout.arena;
    final two = rects.textRects(arena.flatFirstChild(document.byId('s')), 0, 2);
    _near(two.single, [-0.5, 10, 11, 10]);
    final one = rects.textRects(arena.flatFirstChild(document.byId('t')), 0, 1);
    _near(one.single, [0, 20, 10, 10]);
  });

  test('an inline block in vertical lines centres on the central '
      'baseline', () {
    // Ahem stands 8px above its baseline and 2px below, its middle 3px up:
    // a 30px box centred there reaches 18px up and 12px down, where on the
    // baseline it would make the line 32px thick.
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">x'
      '<span style="display:inline-block;width:30px;height:10px"></span>'
      '</div>',
    );
    expect(document.rect('v')[2], 30);
  });

  test('a box writing across inside one writing down is laid out and '
      'drawn across', () async {
    // Its line runs across as wide as its text, the viewport's width giving
    // the room, and the box stacks as a block of the flow, from the right.
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'height:50px;margin-left:20px"><div id="h" '
      'style="writing-mode:horizontal-tb;color:#f00">ab cd</div>x</div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v'), [20, 0, 60, 50]);
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('h')).single, [30, 0, 50, 10]);
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(35, 5), red);
    expect(pixels.at(75, 5), red);
    expect(pixels.at(55, 5), 0xFFFFFFFF);
    expect(pixels.at(35, 15), 0xFFFFFFFF);
    expect(HitTester(document.layout).hitTest(75, 5), document.byId('h'));
  });

  test('a page written down from the root fills the viewport along its '
      'lines and starts at its right edge', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><html style="writing-mode:vertical-rl"><body>'
      '<p id="a" style="margin:0;color:#f00">ab</p>'
      '<p id="b" style="margin:0">cd</p></body></html>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('a')).single, [90, 0, 10, 100]);
    _near(rects.of(document.byId('b')).single, [80, 0, 10, 100]);
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(95, 15), red);
    expect(pixels.at(95, 25), 0xFFFFFFFF);
    expect(HitTester(document.layout).hitTest(85, 5), document.byId('b'));
  });

  test('a page written down from the right scrolls across to the left', () {
    final paragraphs = [
      for (var index = 1; index <= 15; index++)
        '<p id="p$index" style="margin:0">ab</p>',
    ].join();
    final document = layoutHtml(
      '<!DOCTYPE html><html style="writing-mode:vertical-rl"><body>'
      '$paragraphs</body></html>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout);
    double left(int index) => rects.of(document.byId('p$index')).single.left;
    expect(left(1), 90);
    expect(left(15), -50);
    // A wheel step down moves on to where the lines stack, until the last.
    expect(document.scrollAcross(0, 30), isTrue);
    expect(left(1), 120);
    expect(document.scrollAcross(0, 100), isTrue);
    expect(left(15), 0);
    expect(document.scrollAcross(0, 10), isFalse);
    expect(document.scrollAcross(20, 0), isTrue);
    expect(left(15), -20);
    document.pump(100, 100);
    expect(left(15), -20);
  });

  test('a page written across does not scroll across', () {
    final document = layoutHtml('<!DOCTYPE html><p>ab</p>');
    expect(document.scrollAcross(10, 10), isFalse);
  });

  test('the body\'s writing mode is the page\'s', () {
    final document = layoutHtml(
      '<!DOCTYPE html><html><body style="writing-mode:vertical-lr">'
      '<p id="a" style="margin:0">ab</p><p id="b" style="margin:0">cd</p>'
      '</body></html>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('a')).single, [0, 0, 10, 100]);
    _near(rects.of(document.byId('b')).single, [10, 0, 10, 100]);
  });

  test('script reads and the pointer finds boxes in vertical lines', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'height:20px;margin-left:30px">$twoWords</div>',
    );
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('r')).single, [40, 0, 10, 20]);
    _near(rects.of(document.byId('b')).single, [30, 0, 10, 20]);
    final hits = HitTester(document.layout);
    expect(hits.hitTest(45, 5), document.byId('r'));
    expect(hits.hitTest(35, 15), document.byId('b'));
  });

  test('padding and borders stay on the sides they are written for', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'padding:5px 1px 2px 3px">ab<span id="s">c</span></div>',
    );
    expect(document.rect('v'), [0, 0, 14, 37]);
    final span = ClientRects(document.layout).of(document.byId('s')).single;
    _near(span, [3, 25, 10, 10]);
  });

  test('an inline box in vertical lines takes its padding and border on the '
      'sides they are written for', () {
    // Left and right are across the lines, top and bottom along them,
    // whichever way the lines read.
    for (final direction in ['ltr', 'rtl']) {
      final document = layoutHtml(
        '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
        'direction:$direction">ab<span id="s" style="padding:0 3px;'
        'border:1px solid">cd</span>ef</div>',
        width: 100,
        height: 100,
      );
      final span = ClientRects(document.layout).of(document.byId('s')).single;
      expect(span.width, closeTo(18, 0.01), reason: direction);
      expect(span.height, closeTo(22, 0.01), reason: direction);
      expect(span.left, closeTo(-4, 0.01), reason: direction);
    }
  });

  test('the edges of an inline box that wraps sit on its first and last '
      'fragments along the lines, the start at the top', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'height:30px">a<span id="s" style="padding:2px 0 5px">b cd ef</span>'
      '</div>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout).of(document.byId('s'));
    expect(rects.length, 3);
    expect(rects.first.top, closeTo(10, 0.01));
    expect(rects.first.bottom, closeTo(22, 0.01));
    expect(rects[1].top, closeTo(0, 0.01));
    expect(rects[1].bottom, closeTo(20, 0.01));
    expect(rects.last.top, closeTo(0, 0.01));
    expect(rects.last.bottom, closeTo(25, 0.01));
  });

  test('text of other sizes in vertical lines stands on the central baseline, '
      'centred across the line with the rest', () {
    // Ahem's middle is 3px above its baseline at 10px and 6px at 20px: on
    // the alphabetic baseline the smaller text would stand 3px off the
    // middle of the larger.
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">a'
      '<span id="s" style="font-size:20px">b</span>'
      '<span id="t" style="font-size:6px">c</span></div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v')[2], 20);
    final rects = ClientRects(document.layout);
    final arena = document.layout.arena;
    final first = arena.flatFirstChild(document.byId('v'));
    _near(rects.textRects(first, 0, 1).single, [5, 0, 10, 10]);
    _near(rects.of(document.byId('s')).single, [0, 10, 20, 20]);
    _near(rects.of(document.byId('t')).single, [7, 30, 6, 6]);
  });

  test('raised text in vertical lines is raised from the central baseline '
      'toward the side the lines start on', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">a'
      '<span id="s" style="vertical-align:super">b</span></div>',
      width: 100,
      height: 100,
    );
    // A third of the 10px font and a pixel: 4.328px, as Chrome truncates it.
    expect(document.rect('v')[2], closeTo(14.328, 0.01));
    final rects = ClientRects(document.layout);
    _near(rects.of(document.byId('s')).single, [4.328, 10, 10, 10]);
  });

  test('an inline block inside text of another size is centred with the '
      'block\'s own text', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl">a'
      '<span style="font-size:20px">b<span id="i" style="display:inline-block;'
      'width:10px;height:10px"></span></span></div>',
      width: 100,
      height: 100,
    );
    expect(document.rect('v')[2], 20);
    final box = ClientRects(document.layout).of(document.byId('i')).single;
    expect(box.left, closeTo(5, 0.01));
  });

  test(
    'a picture in vertical lines keeps its size and stands upright',
    () async {
      for (final mode in ['vertical-rl', 'vertical-lr', 'sideways-lr']) {
        final document = FluffyDocument(fonts: _ahem, replacedSizes: _Halves());
        document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
        document.loadString(
          '<!DOCTYPE html><div style="writing-mode:$mode;height:60px">'
          '<img id="i" src="a.svg" width="40" height="20"></div>',
        );
        document.pump(100, 100);
        final box = ClientRects(document.layout).of(document.byId('i')).single;
        expect(box.width, 40, reason: mode);
        expect(box.height, 20, reason: mode);
        final pixels = await renderPixels(document, width: 100, height: 100);
        final left = box.left.round() + 5;
        final right = box.right.round() - 5;
        final middle = (box.top + box.height / 2).round();
        expect(pixels.at(left, middle), red, reason: mode);
        expect(pixels.at(right, middle), blue, reason: mode);
      }
    },
  );

  /// The left edges of the lines of the text node [id] holds.
  List<double> lineLefts(FluffyDocument document, String id) {
    final text = document.layout.arena.flatFirstChild(document.byId(id));
    final length = document.layout.arena.textOf(text).length;
    return [
      for (final rect in ClientRects(
        document.layout,
      ).textRects(text, 0, length))
        rect.left,
    ];
  }

  test('a vertical-lr box inside vertical-rl lines stacks its own lines from '
      'the left', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-rl;'
      'height:20px"><div id="c" style="writing-mode:vertical-lr;height:20px">'
      'aa bb cc</div></div>',
      width: 100,
      height: 100,
    );
    expect(lineLefts(document, 'c'), [0, 10, 20]);
  });

  test('a vertical-rl box inside vertical-lr lines stacks its own lines from '
      'the right', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div id="v" style="writing-mode:vertical-lr;'
      'height:20px"><div id="c" style="writing-mode:vertical-rl;height:20px">'
      'aa bb cc</div></div>',
      width: 100,
      height: 100,
    );
    expect(lineLefts(document, 'c'), [20, 10, 0]);
  });

  test('a vertical-lr inline block stacks its lines from the left in '
      'vertical-rl and in vertical-lr lines', () {
    for (final outer in ['vertical-rl', 'vertical-lr']) {
      final document = layoutHtml(
        '<!DOCTYPE html><div style="writing-mode:$outer;height:60px">a'
        '<span id="c" style="display:inline-block;writing-mode:vertical-lr;'
        'height:20px">aa bb cc</span></div>',
        width: 100,
        height: 100,
      );
      final left = ClientRects(document.layout).of(document.byId('c')).single;
      final lefts = lineLefts(document, 'c');
      expect(lefts.length, 3, reason: outer);
      expect(lefts[0], closeTo(left.left, 0.01), reason: outer);
      expect(lefts[1], closeTo(left.left + 10, 0.01), reason: outer);
      expect(lefts[2], closeTo(left.left + 20, 0.01), reason: outer);
    }
  });

  test('the sides of the boxes inside a box of the other vertical mode stay '
      'where they are written', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="writing-mode:vertical-rl;height:20px">'
      '<div id="c" style="writing-mode:vertical-lr;height:20px;display:flow-root">'
      '<div id="p" style="width:10px;margin:0 2px 0 4px"></div>'
      '<div id="q" style="width:10px"></div></div></div>',
      width: 100,
      height: 100,
    );
    final rects = ClientRects(document.layout);
    expect(rects.of(document.byId('c')).single.width, 26);
    _near(rects.of(document.byId('p')).single, [
      rects.of(document.byId('c')).single.left + 4,
      0,
      10,
      20,
    ]);
    _near(rects.of(document.byId('q')).single, [
      rects.of(document.byId('c')).single.left + 16,
      0,
      10,
      20,
    ]);
  });

  test('a vertical-lr box inside vertical-rl lines is drawn and hit from the '
      'left', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="writing-mode:vertical-rl;height:10px">'
      '<div id="c" style="writing-mode:vertical-lr;height:10px">'
      '<span id="r" style="color:#f00">a</span> '
      '<span id="b" style="color:#00f">b</span></div></div>',
      width: 100,
      height: 100,
    );
    final pixels = await renderPixels(document, width: 100, height: 100);
    expect(pixels.at(5, 5), red);
    expect(pixels.at(15, 5), blue);
    final hits = HitTester(document.layout);
    expect(hits.hitTest(5, 5), document.byId('r'));
    expect(hits.hitTest(15, 5), document.byId('b'));
  });

  /// What lines of [mode] in the box of the same size look like, with the
  /// same words: where `ab` and `de` fall, as pixels of the 20 by 20 box.
  Map<String, List<(int, int, int)>> facing() => {
    'vertical-rl': [(15, 5, red), (15, 15, red), (5, 5, blue), (5, 15, blue)],
    'vertical-lr': [(5, 5, red), (5, 15, red), (15, 5, blue), (15, 15, blue)],
    'sideways-lr': [(5, 15, red), (5, 5, red), (15, 15, blue), (15, 5, blue)],
  };

  test('a box of one of the vertical modes inside lines of another stacks '
      'and runs its own lines as it does alone', () async {
    final modes = facing();
    for (final outer in modes.keys) {
      for (final inner in modes.keys) {
        if (outer == inner) continue;
        final document = layoutHtml(
          '<!DOCTYPE html><div style="writing-mode:$outer;height:20px">'
          '<div id="c" style="writing-mode:$inner;height:20px">$twoWords'
          '</div></div>',
          width: 100,
          height: 100,
        );
        final pixels = await renderPixels(document, width: 100, height: 100);
        final expected = modes[inner] ?? <(int, int, int)>[];
        for (final (x, y, color) in expected) {
          expect(
            pixels.at(x, y),
            color,
            reason: '$inner in $outer at $x, $y',
          );
        }
        final hits = HitTester(document.layout);
        for (final (x, y, color) in expected) {
          final id = switch (color == red) {
            true => 'r',
            false => 'b',
          };
          expect(
            hits.hitTest(x.toDouble(), y.toDouble()),
            document.byId(id),
            reason: '$inner in $outer hit at $x, $y',
          );
        }
      }
    }
  });

  test('a sideways-lr box inside vertical-rl lines starts its lines at the '
      'bottom and stacks them from the left', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="writing-mode:vertical-rl;height:20px">'
      '<div id="c" style="writing-mode:sideways-lr;height:20px">a bb cc'
      '</div></div>',
      width: 100,
      height: 100,
    );
    final text = document.layout.arena.flatFirstChild(document.byId('c'));
    final rects = ClientRects(document.layout).textRects(text, 0, 7);
    expect([for (final rect in rects) rect.left], [0, 10, 20]);
    final tops = [for (final rect in rects) rect.top];
    expect(tops[0], closeTo(10, 0.01));
    expect(tops[1], closeTo(0, 0.01));
    expect(tops[2], closeTo(0, 0.01));
  });

  const placed =
      'writing-mode:vertical-lr;position:relative;height:100px;width:60px';
  const mark = 'position:absolute;width:10px;height:10px;background:#f00';

  /// A box at the right edge of a flow that stacks from the right, mirrored
  /// as the `vertical-lr` box it holds is, with [inside] in it.
  Future<(FluffyDocument, Pixels)> inMirrored(
    String inside, {
    String style = placed,
    String outer = 'writing-mode:vertical-rl;height:100px',
  }) async {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="$outer"><div id="n" style="$style">$inside'
      '</div></div>',
      width: 100,
      height: 100,
    );
    return (document, await renderPixels(document, width: 100, height: 100));
  }

  test('a box placed against a box that mirrors what it holds stands where '
      'its sides say, drawn, hit and measured', () async {
    final (document, pixels) = await inMirrored(
      '<div id="a" style="$mark;left:5px;top:5px"></div>',
    );
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [5, 5, 10, 10],
    );
    expect(pixels.at(10, 10), red);
    expect(pixels.at(50, 10), 0xFFFFFFFF);
    final hits = HitTester(document.layout);
    expect(hits.hitTest(10, 10), document.byId('a'));
    expect(hits.hitTest(50, 10), document.byId('n'));
  });

  test('a box placed by its right and bottom sides against a box that '
      'mirrors what it holds', () async {
    final (document, pixels) = await inMirrored(
      '<div id="a" style="$mark;right:5px;bottom:5px"></div>',
    );
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [45, 85, 10, 10],
    );
    expect(pixels.at(50, 90), red);
    expect(pixels.at(10, 90), 0xFFFFFFFF);
  });

  test('a box placed against the padding box of a box that mirrors what it '
      'holds reaches the padding', () async {
    final (document, pixels) = await inMirrored(
      '<div id="a" style="$mark;left:0;top:0"></div>',
      style: '$placed;padding-left:12px',
    );
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [0, 0, 10, 10],
    );
    expect(pixels.at(5, 5), red);
  });

  test('a box placed against a box outside the one that mirrors what it '
      'holds is not mirrored with it', () async {
    final (document, pixels) = await inMirrored(
      '<div id="a" style="$mark;left:5px;top:5px"></div>',
      style: 'writing-mode:vertical-lr;height:100px;width:60px',
      outer: 'writing-mode:vertical-rl;height:100px;position:relative',
    );
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [5, 5, 10, 10],
    );
    expect(pixels.at(10, 10), red);
    expect(pixels.at(50, 10), 0xFFFFFFFF);
  });

  test('a fixed box inside a box that mirrors what it holds is placed against '
      'the viewport, not mirrored with the boxes around it', () async {
    final (document, pixels) = await inMirrored(
      '<div id="a" style="position:fixed;width:20px;height:12px;'
      'background:#f00;left:30px;top:5px"></div>',
    );
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [30, 5, 20, 12],
    );
    expect(_inkOf(pixels, red), [30, 5, 50, 17]);
    final hits = HitTester(document.layout);
    expect(hits.hitTest(35, 8), document.byId('a'));
    expect(hits.hitTest(10, 8), isNot(document.byId('a')));
  });

  test('a fixed box in a page with padding and a wrapper, inside nested '
      'vertical boxes, is where the viewport puts it', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;padding:8px;width:384px">'
      '<div style="width:360px"><div style="writing-mode:vertical-rl;'
      'height:150px"><div id="n" style="writing-mode:vertical-lr;'
      'position:relative;height:100px;width:90px"><div id="a" '
      'style="position:fixed;left:30px;top:5px;width:20px;height:12px;'
      'background:#f00"></div></div></div></div>',
      width: 400,
      height: 300,
    );
    final pixels = await renderPixels(document, width: 400, height: 300);
    _near(
      ClientRects(document.layout).of(document.byId('a')).single,
      [30, 5, 20, 12],
    );
    expect(_inkOf(pixels, red), [30, 5, 50, 17]);
  });

  test('an inline block of another vertical mode on a sideways line stands '
      'on the baseline by its margin edge, as a line of upright text '
      'centres it (Chrome 155, Ahem 10px)', () {
    String line(String id, String mode, String inner) =>
        '<div style="width:360px"><div id="$id" style="writing-mode:$mode;'
        'height:150px">Down <span id="${id}b" style="display:inline-block;'
        'writing-mode:$inner;height:40px;padding:3px">one two three four'
        '</span> text</div></div>';
    final document = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px Ahem">'
      '${line('a1', 'sideways-lr', 'vertical-rl')}'
      '${line('a2', 'sideways-lr', 'vertical-lr')}'
      '${line('a3', 'sideways-rl', 'vertical-lr')}'
      '${line('a4', 'vertical-rl', 'sideways-lr')}'
      '${line('a5', 'sideways-lr', 'sideways-rl')}'
      '${line('a6', 'vertical-rl', 'vertical-lr')}',
      width: 800,
      height: 600,
    );
    List<double> across(String id) {
      final rect = ClientRects(document.layout).of(document.byId(id)).single;
      return [rect.left, rect.width];
    }

    expect(
      [
        for (final id in ['a1', 'a2', 'a3', 'a4', 'a5', 'a6']) across(id),
      ],
      [
        [0, 48],
        [0, 48],
        [0, 48],
        [0, 46],
        [0, 48],
        [0, 46],
      ],
    );
    expect(
      [
        for (final id in ['a1b', 'a2b', 'a3b', 'a4b', 'a5b', 'a6b']) across(id),
      ],
      [
        [0, 46],
        [0, 46],
        [2, 46],
        [0, 46],
        [0, 46],
        [0, 46],
      ],
    );
  });

  test('a vertical flex item is as wide as its line', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="display:flex"><b id="v" '
      'style="writing-mode:vertical-rl">abc</b><span id="s">x</span></div>',
    );
    expect(document.rect('v'), [0, 0, 10, 30]);
    expect(document.boxOf('s').x, 10);
  });
}

void _near(Rect rect, List<double> expected) {
  final actual = [rect.left, rect.top, rect.width, rect.height];
  for (var index = 0; index < 4; index++) {
    expect(actual[index], closeTo(expected[index], 0.01));
  }
}

/// The box ([left], [top], [right], [bottom]) around the pixels of [color].
List<int> _inkOf(Pixels pixels, int color) {
  var left = pixels.width;
  var top = pixels.height;
  var right = -1;
  var bottom = -1;
  for (var y = 0; y < pixels.height; y++) {
    for (var x = 0; x < pixels.width; x++) {
      if (pixels.at(x, y) != color) continue;
      left = math.min(left, x);
      top = math.min(top, y);
      right = math.max(right, x + 1);
      bottom = math.max(bottom, y + 1);
    }
  }
  return [left, top, right, bottom];
}
