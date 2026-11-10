import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The margins of an isolated inline box (unicode-bidi: isolate, as the
// default sheet sets it on a list item) stay with the box where a line
// wraps between such boxes, as those of a plain span do. They were written
// as spacers outside the box's isolate, and the line could break between
// the start spacer and the isolate it opens: the next item's start margin
// stayed at the end of the line before, which a centred line counted, so
// every line stood off by it (arwiki's portal bar, nowrap list items 24px
// apart in a centred list read from the right).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<List<ui.Rect>> rectsOf(String tag) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/30px sans-serif">'
      '<style>ul{width:300px;padding:0;margin:0;list-style:none;'
      'text-align:center} .i{display:inline;margin:0 24px;'
      'white-space:nowrap}</style><ul dir="rtl">'
      '<$tag class="i" id="a">אאאא בבבב גגגג</$tag>\n'
      '<$tag class="i" id="b">דדדד הההה</$tag>\n'
      '<$tag class="i" id="c">וווו זזזז</$tag></ul>',
    );
    final rects = ClientRects(doc.layout);
    return [
      for (final id in ['a', 'b', 'c']) rects.of(doc.byId(id)),
    ];
  }

  test('an isolated box wraps with its edges, as a plain span does', () {
    final items = rectsOf('li');
    final spans = rectsOf('span');
    for (var index = 0; index < 3; index++) {
      expect(items[index], hasLength(1));
      expect(items[index].single.left, closeTo(spans[index].single.left, 0.01));
      expect(items[index].single.top, closeTo(spans[index].single.top, 0.01));
    }
  });
}
