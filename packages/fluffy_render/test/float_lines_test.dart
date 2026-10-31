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

  test('a line beside a float that wraps after a hyphen ends at a space', () {
    final doc = layoutHtml(
      '<div id="d" style="width:100px"><span class="l" '
      'style="width:40px;height:10px"></span>aa bb-cc dd ee ff</div>',
      css: css,
    );
    expect(lines(doc, 'd'), [(40, 60, 0), (0, 80, 10), (0, 50, 20)]);
  });
}
