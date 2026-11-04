import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A positioned box sized to its content gets the room its containing block
// leaves between its insets, as Chrome sizes it: a box at left:300px of a
// 400px block wraps in 100px, and a negative inset gives it more room than
// the block has (github.com's menu, right: calc(100% - 100vw + 32px) in a
// block 0 wide, laid its columns out at their widest).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a box sized to its content wraps in the room its insets leave', () {
    const text = 'aa bb cc dd ee ff gg';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="position:relative;width:400px;height:100px">'
      '<div id="a" style="position:absolute;left:300px">$text</div>'
      '<div id="b" style="position:absolute;left:300px;width:fit-content">'
      '$text</div>'
      '<div id="c" style="position:absolute;right:250px;margin-left:10px;'
      'width:fit-content">$text</div></div>'
      '<div style="position:relative;width:0">'
      '<div id="d" style="position:absolute;left:0;right:-600px;'
      'width:fit-content">$text</div></div>',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 100);
    expect(doc.boxOf('c').width, 140);
    expect(doc.boxOf('d').width, 200);
  });
}
