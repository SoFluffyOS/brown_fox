import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `aspect-ratio` is the ratio of the box `box-sizing` names, a picture's
// too, unless it holds `auto`, which makes it the content box's whatever
// the box sizing, as Chrome reads it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto makes the ratio the content box', () {
    const box = 'box-sizing:border-box;padding:10px';
    const svg =
        'data:image/svg+xml,<svg xmlns=%22http://www.w3.org/2000/svg%22 '
        'width=%2240%22 height=%2240%22/>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><div style="width:600px">'
      '<img id="b" style="display:block;width:100px;$box;aspect-ratio:2/1" '
      'src="$svg">'
      '<div id="d" style="width:100px;$box;aspect-ratio:auto 2/1"></div>'
      '<div id="e" style="width:100px;$box;aspect-ratio:2/1"></div>'
      '<span id="f" style="display:inline-block;height:60px;$box;'
      'aspect-ratio:auto 2/1"></span></div></body>',
    );
    expect(doc.boxOf('b').height, 50);
    expect(doc.boxOf('d').height, 60);
    expect(doc.boxOf('e').height, 50);
    expect(doc.boxOf('f').width, 100);
  });
}
