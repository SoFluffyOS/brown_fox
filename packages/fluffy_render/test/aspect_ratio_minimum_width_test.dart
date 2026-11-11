import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box whose width its height and an `aspect-ratio` give is at least as
// wide as its content at its narrowest, its automatic minimum, as Chrome
// sizes it; a `min-width` of its own or a box that clips does without it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a ratio width is no narrower than the content', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="f" style="float:left;box-sizing:border-box;height:60px;'
      'padding:10px;aspect-ratio:2"><div style="width:900px"></div></div>'
      '<div id="h" style="float:left;clear:left;height:60px;padding:10px;'
      'aspect-ratio:2"><div style="width:900px"></div></div>'
      '<div id="o" style="float:left;clear:left;height:60px;padding:10px;'
      'aspect-ratio:2;overflow:hidden"><div style="width:900px"></div></div>'
      '<div id="m" style="float:left;clear:left;height:60px;padding:10px;'
      'aspect-ratio:2;min-width:0"><div style="width:900px"></div></div>'
      '</body>',
    );
    expect(doc.boxOf('f').width, 920);
    expect(doc.boxOf('h').width, 920);
    expect(doc.boxOf('o').width, 140);
    expect(doc.boxOf('m').width, 140);
  });
}
