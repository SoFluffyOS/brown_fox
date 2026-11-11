import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `background-clip: text` clips the background alone: the box's border and
// its shadows are drawn as they are, as Chrome draws them. They were drawn
// into the layer the text cuts the background out of, and went with it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a text-clipped box keeps its border and its shadow', () async {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;background:#fff">'
      '<div style="margin:10px;width:40px;height:20px;'
      'border:5px solid #0f0;box-shadow:0 0 0 4px #00f;'
      'background:#f00;background-clip:text;color:transparent"></div>'
      '</body>',
      width: 100,
      height: 60,
    );
    final px = await renderPixels(doc, width: 100, height: 60);
    expect(px.at(12, 20), 0xFF00FF00);
    expect(px.at(8, 20), 0xFF0000FF);
    expect(px.at(30, 20), 0xFFFFFFFF);
  });
}
