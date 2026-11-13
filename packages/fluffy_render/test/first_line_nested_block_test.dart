import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `::first-line` box of a block sits inside the first block its first
/// line runs in: that block's own values give way to the line's, as those of
/// every block between do, while inline elements inside keep theirs, as in
/// Chrome (probe t1064). Ahem glyphs are one em wide: each letter is read as
/// its width.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css = '#d::first-line { font-size: 20px; line-height: 20px }';

  double width(FluffyDocument doc, String id, int at) {
    var node = doc.byId(id);
    while (doc.arena.tagAtom[node] != Atoms.text) {
      node = doc.arena.firstChildIdx[node];
    }
    final rect = ClientRects(doc.layout).textRects(node, at, at + 1).first;
    return (rect.width * 100).roundToDouble() / 100;
  }

  test('the line overrides the first block\'s own size', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;font:10px/10px Ahem">'
      '<p id="p" style="margin:0;font-size:5px;line-height:30px">aa bb</p>'
      '</div>',
      css: css,
    );
    expect(width(doc, 'p', 0), 20);
    expect(doc.boxOf('p').height, 20);
  });

  test('through blocks between with sizes of their own', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;font:10px/10px Ahem">'
      '<div style="font-size:5px"><p id="p" style="margin:0;font-size:6px">'
      'aa bb</p></div></div>',
      css: css,
    );
    expect(width(doc, 'p', 0), 20);
  });

  test('inline elements in the block keep their own values', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;font:10px/10px Ahem">'
      '<p style="margin:0;font-size:5px"><span id="s">aa</span> '
      '<b id="b" style="font-size:12px">bb</b> <small id="m">cc</small></p>'
      '</div>',
      css: css,
    );
    expect(width(doc, 's', 0), 20);
    expect(width(doc, 'b', 0), 12);
    // `small` is smaller than its parent: 20px / 1.2.
    expect(width(doc, 'm', 0), closeTo(16.67, 0.02));
  });

  test('the first block\'s own ::first-line wins', () {
    final doc = layoutHtml(
      '<div id="d" style="width:300px;font:10px/10px Ahem">'
      '<p id="p" style="margin:0;font-size:5px">aa bb</p></div>',
      css: '$css #p::first-line { font-size: 30px }',
    );
    expect(width(doc, 'p', 0), 30);
  });
}
