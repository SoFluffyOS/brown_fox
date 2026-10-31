import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A space two text nodes collapse into is the first node's, as Chrome
// counts it, when nothing that takes room stands between them: a comment,
// a float, a box out of flow or one not shown (line probe: floats f33,
// spaces p20 to p23).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The left and right of each text node in [id], to the nearest pixel.
  List<(int, int)> texts(FluffyDocument doc, String id) {
    final out = <(int, int)>[];
    for (
      var node = doc.arena.firstChildIdx[doc.byId(id)];
      node >= 0;
      node = doc.arena.nextSiblingIdx[node]
    ) {
      if (doc.arena.tagAtom[node] != Atoms.text) continue;
      final rects = ClientRects(
        doc.layout,
      ).textRects(node, 0, doc.arena.textOf(node).length);
      if (rects.isEmpty) continue;
      out.add((rects.first.left.round(), rects.last.right.round()));
    }
    return out;
  }

  for (final (name, between) in [
    ('a comment', '<!-- note -->'),
    ('a float', '<span style="float:right;width:5px;height:5px"></span>'),
    ('a box not shown', '<span style="display:none">x</span>'),
    ('a box out of flow', '<span style="position:absolute">x</span>'),
  ]) {
    test('the space around $name is the text before it', () {
      final doc = layoutHtml(
        '<div id="d" style="width:200px">aa $between bb</div>',
      );
      expect(texts(doc, 'd'), [(0, 30), (30, 50)]);
    });
  }
}
