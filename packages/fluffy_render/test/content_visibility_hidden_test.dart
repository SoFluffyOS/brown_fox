import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `content-visibility: hidden` contains a box's size and draws none of its
// contents, and `contain-intrinsic-size` gives such a box, or one that
// `contain: size` contains, the size its content would have, as Chrome
// lays them out; `auto` before the length is the size the box last had,
// which here it has not. Both were dropped as unknown.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a hidden box takes its intrinsic size, not its content', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="a" style="content-visibility:hidden;'
      'contain-intrinsic-size:50px 70px;width:200px">'
      '<div style="height:100px"></div></div>'
      '<div id="b" style="content-visibility:hidden">'
      '<div style="height:100px"></div></div>'
      '<div id="c" style="contain-intrinsic-size:400px">'
      '<div style="height:30px"></div></div>'
      '<div id="d" style="contain:size;contain-intrinsic-size:auto 40px">'
      '<div style="height:30px"></div></div>'
      '<div style="display:flex"><div id="e" style="content-visibility:'
      'hidden;contain-intrinsic-size:50px 70px"><div style="width:300px">'
      '</div></div></div>'
      '</body>',
    );
    expect(doc.boxOf('a').height, 70);
    expect(doc.boxOf('a').width, 200);
    expect(doc.boxOf('b').height, 0);
    expect(doc.boxOf('c').height, 30);
    expect(doc.boxOf('d').height, 40);
    expect(doc.boxOf('e').width, 50);
  });

  test('a hidden box draws none of its contents', () async {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;background:#fff">'
      '<div style="content-visibility:hidden;height:40px;'
      'background:#00f"><div style="height:20px;background:#f00"></div>'
      '</div></body>',
      width: 50,
      height: 50,
    );
    final px = await renderPixels(doc, width: 50, height: 50);
    expect(px.at(10, 10), 0xFF0000FF);
  });
}
