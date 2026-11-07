import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Each line of a paragraph beside floats stands in the room the floats
// leave at its own height, as Chrome lays lines out (line probe page
// floats): the lines beside a float are shortened, the lines below it take
// the whole width, and a line with no room beside a float moves below it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } div { line-height: 10px } '
      '.l { float: left } .r { float: right }';

  /// The left and right of each line of the text node after the float in
  /// [id], to the nearest pixel, with its top.
  List<(int, int, int)> lines(FluffyDocument doc, String id) {
    var text = doc.arena.firstChildIdx[doc.byId(id)];
    while (doc.arena.isElement(text)) {
      text = doc.arena.nextSiblingIdx[text];
    }
    final rects = ClientRects(doc.layout).textRects(
      text,
      0,
      doc.arena.textOf(text).length,
    );
    return [
      for (final rect in rects)
        (rect.left.round(), rect.right.round(), rect.top.round()),
    ];
  }

  test('lines beside a left float are shortened, those below are not', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:20px"></span>aaa bbb ccc ddd eee fff</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [
      (40, 70, 0),
      (40, 70, 10),
      (0, 70, 20),
      (0, 70, 30),
    ]);
  });

  test('lines beside a right float end at it', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="r" '
      'style="width:40px;height:20px"></span>aaa bbb ccc ddd eee fff</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [
      (0, 30, 0),
      (0, 30, 10),
      (0, 70, 20),
      (0, 70, 30),
    ]);
  });

  test('aligned lines stand at their edge of the room beside a float', () {
    final right = layoutHtml(
      '<div id="d" style="width:100px;text-align:right"><span class="l" '
      'style="width:40px;height:10px"></span>aaa bbb ccc ddd</div>',
      css: css,
    );
    expect(lines(right, 'd'), [(70, 100, 0), (30, 100, 10), (70, 100, 20)]);
    final centered = layoutHtml(
      '<div id="d" style="width:100px;text-align:center"><span class="l" '
      'style="width:40px;height:10px"></span>aaa bbb ccc ddd</div>',
      css: css,
    );
    expect(lines(centered, 'd'), [(55, 85, 0), (15, 85, 10), (35, 65, 20)]);
  });

  test('a word with no room beside a float moves below it', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:30px"></span>aaa bbb ccccccc ddd</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [
      (40, 70, 0),
      (40, 70, 10),
      (0, 70, 30),
      (0, 30, 40),
    ]);
  });

  test('lines reading from the right end at a float on the right', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;direction:rtl"><span class="r" '
      'style="width:40px;height:10px"></span>aaa bbb ccc ddd</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(30, 60, 0), (30, 100, 10), (70, 100, 20)]);
  });

  test('a paragraph built again after the pool dropped it keeps its lines', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:20px"></span>aaa bbb ccc ddd eee fff</div>',
      css: css,
    );
    for (final run in doc.layout.store.runs[doc.byId('d')] ?? const []) {
      doc.layout.paragraphs.remove(run.id);
    }
    expect(lines(doc, 'd'), [
      (40, 70, 0),
      (40, 70, 10),
      (0, 70, 20),
      (0, 70, 30),
    ]);
  });

  test('a float met between words stands on the line it is met on', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px">aaa bbb ccc <span id="f" class="r" '
      'style="width:40px;height:20px"></span>ddd eee fff</div>',
      css: css,
    );
    // "aaa bbb" fills the first line; the float, met after "ccc" on the
    // second, has room there and stands at its top.
    expect(doc.boxOf('f').y, 10);
    expect(lines(doc, 'd'), [(0, 70, 0), (0, 30, 10)]);
  });

  test('a <br> that clears a float starts the next line below it', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:30px"></span>aaa<br clear="left">bbb ccc</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 70, 0)]);
    final rest = ClientRects(doc.layout).textRects(
      doc.arena.lastChildIdx[doc.byId('d')],
      0,
      7,
    );
    expect([for (final rect in rest) (rect.left, rect.top)], [(0, 30)]);
  });

  test('a line beside a float wraps after a hyphen', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:10px"></span>aa bb-cc dd ee ff</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 100, 0), (0, 80, 10), (0, 20, 20)]);
  });

  test('Japanese beside a float wraps between characters, each line in '
      'its room', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:20px"></span>日本語の文章を書きます'
      '日本語の文章を書きます</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 100, 0), (40, 100, 10), (0, 100, 20)]);
  });

  test('justified lines beside a float fill the room it leaves', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;text-align:justify"><span class="l" '
      'style="width:40px;height:20px"></span>aa bb cc dd ee ff gg hh</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [
      (40, 100, 0),
      (40, 100, 10),
      (0, 100, 20),
      (0, 20, 30),
    ]);
  });

  test('justified lines beside a float fill their room exactly, the text '
      'engine keeping each on one line', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;text-align:justify"><span class="l" '
      'style="width:40px;height:20px"></span>aa bb <b id="b" style="padding:0 2px">'
      'c</b> dd ee ff gg hh</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 100, 0)]);
    final bold = ClientRects(doc.layout).of(doc.byId('b')).single;
    expect([bold.left.round(), bold.top.round()], [40, 10]);
  });

  test('a justified line beside a float ended by <br> is not stretched', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;text-align:justify"><span class="r" '
      'style="width:40px;height:20px"></span>aa b<br>cc dd ee</div>',
      css: css,
    );
    final float = doc.arena.firstChildIdx[doc.byId('d')];
    final text = doc.arena.nextSiblingIdx[float];
    final after = doc.arena.nextSiblingIdx[doc.arena.nextSiblingIdx[text]];
    final rects = ClientRects(doc.layout).textRects(after, 0, 8);
    expect(lines(doc, 'd'), [(0, 40, 0)]);
    expect([for (final rect in rects) rect.right.round()], [60, 20]);
  });

  test('a preserved space a line beside a float ends at hangs in a rect '
      'of its own', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;white-space:pre-wrap"><span '
      'class="l" style="width:40px;height:20px"></span>aa bb cc dd ee ff'
      '</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [
      (40, 90, 0),
      (90, 100, 0),
      (40, 90, 10),
      (90, 100, 10),
      (0, 50, 20),
    ]);
  });

  test('a line beside a float may end before a raised element where the '
      'text before it lets it, with no space there', () {
    // "bb." then "[1]": a line may wrap after the full stop, as before a
    // reference that follows one; the line beside the float ends there
    // rather than at the space before "bb.".
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:20px"></span>aa bb.<span id="s" '
      'style="vertical-align:4px">[1]</span> cc</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 100, 0)]);
    expect(doc.rect('s')[0], closeTo(40, 0.01));
  });
}
