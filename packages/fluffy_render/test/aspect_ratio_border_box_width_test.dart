import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// With `box-sizing: border-box`, the width a set height and an
// `aspect-ratio` give is that of the border box, as Chrome sizes it, not
// that of the content box with the padding added back: MDN's sidebar
// badges, 0.8em tall with padding, were a third of their width.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a border-box shrink-to-fit width comes from the border-box height', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div><span id="a" style="display:inline-block;height:20px;'
      'aspect-ratio:2/1;box-sizing:border-box;padding:4px"></span></div>'
      '<div><span id="b" style="display:inline-block;height:20px;'
      'aspect-ratio:2/1;padding:4px"></span></div></body>',
    );
    expect(doc.boxOf('a').width, 40);
    expect(doc.boxOf('a').height, 20);
    expect(doc.boxOf('b').width, 48);
  });
}
