import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The width and height attributes of an image are presentational hints,
// width: 75px and height: 25px: a CSS height alone changes only the
// height, and a CSS width alone only the width, as Chrome sizes them,
// loaded or not. The other side followed the attributes' ratio instead
// (gnu.org's FSF logo, width="75" height="25" with height: 2em, came out
// 96 wide where Chrome keeps 75).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a CSS size on one side leaves the attribute on the other', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<img id="a" style="display:block;height:32px" src="missing.png" '
      'alt="" width="75" height="25">'
      '<img id="b" style="display:block;width:30px" src="missing.png" '
      'alt="" width="75" height="25">'
      '<img id="c" style="float:left;height:32px" src="missing.png" '
      'alt="" width="75" height="25">',
    );
    expect(doc.rect('a'), [0, 0, 75, 32]);
    expect(doc.rect('b'), [0, 32, 30, 25]);
    expect(doc.rect('c'), [0, 57, 75, 32]);
  });

  test('a CSS size on the same side overrides the attribute', () {
    // basecamp.com's tour thumbnail: a 1600 by 900 picture filling a 16/9
    // grid 45px tall.
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="display:grid;height:45px;width:80px">'
      '<img id="a" style="display:block;width:100%;height:100%" '
      'src="missing.png" alt="" width="1600" height="900"></div>',
    );
    expect(doc.rect('a'), [0, 0, 80, 45]);
  });
}
