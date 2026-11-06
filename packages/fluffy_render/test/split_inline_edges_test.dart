import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an inline split around a block opens its piece before the block with '
      'its start edge and closes the one after with its end edge', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:300px">lead <span id=s '
      'style="padding:0 5px;border:1px solid">in <div>blk</div> out</span>'
      ' <i id=t>tail</i></div>',
    );
    final rects = ClientRects(page.layout);
    final span = page.byId('s');
    final inside = page.arena.flatFirstChild(span);
    expect(rects.textRects(inside, 0, 2).single.left, 56);
    expect(rects.of(span).first.left, 50);
    expect(rects.of(page.byId('t')).single.left, 46);
  });
}
