import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the boxes of keep-all text take in the word joiners the paragraph '
      'holds between its letters', () {
    final page = layoutHtml(
      '<div style="font:10px/10px x"><span id=s style="word-break:keep-all">'
      '한국어 ab</span></div>',
    );
    final rects = ClientRects(page.layout);
    final span = page.byId('s');
    expect(rects.of(span).single.width, 60);
    final text = page.arena.flatFirstChild(span);
    expect(rects.textRects(text, 1, 3).single.width, 20);
    expect(rects.textRects(text, 0, 3).single.width, 30);
  });
}
