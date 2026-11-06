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

  test('a piece of a split inline that holds a box alone is the box\'s width '
      'on its line, and the inline goes on past its last block in an empty '
      'piece', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:300px"><span id=s>'
      '<i style="display:inline-block;width:20px;height:10px"></i>'
      '<div>blk</div></span></div>',
    );
    final rects = ClientRects(page.layout).of(page.byId('s'));
    expect(rects, hasLength(3));
    expect(rects.first.width, 20);
    expect(rects[1].width, 300);
    expect(rects.last.width, 0);
    expect(rects.last.top, rects[1].bottom);
  });

  test('a picture set inline keeps its own box as its rect', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x;width:300px">a <img id=i src="x" '
      'width="30" height="40" alt="" style="display:inline"> b</div>',
    );
    final rects = ClientRects(page.layout).of(page.byId('i'));
    expect(rects.single.height, 40);
  });
}
