import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline that holds a block and nothing else on a line has the rects
/// Chrome gives the box it wraps the block in: as wide as the content of
/// the block around, from the block's border to its border, with an empty
/// piece before at the block's start and one after below its margin
/// (Hacker News' vote links; probe blockinline).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a link around a block spans the line it stands on', () {
    final page = layoutHtml(
      '<div style="width:300px;padding:0 5px"><a id="a"><div '
      'style="width:10px;height:10px;margin:3px 2px 6px"></div></a></div>',
    );
    final rects = ClientRects(page.layout).of(page.byId('a'));
    expect(
      [
        for (final rect in rects)
          [rect.left, rect.top, rect.width, rect.height],
      ],
      [
        [5, 3, 0, 0],
        [5, 3, 300, 10],
        [5, 19, 0, 0],
      ],
    );
  });
}
