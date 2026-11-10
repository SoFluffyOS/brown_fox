import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `safe` in a flex item's `align-self`, or the container's `align-items`,
// keeps an item too big for its line at the line's cross start, as Chrome
// aligns it, where the keyword alone lets it spill over both sides or
// before the start.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a safely aligned item too tall for its line starts at its top', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="display:flex;height:50px;align-items:safe center">'
      '<div id="a" style="width:10px;height:80px"></div></div>'
      '<div style="display:flex;height:50px;margin-top:50px;'
      'align-items:center"><div id="b" style="width:10px;height:80px">'
      '</div></div>'
      '<div style="display:flex;height:50px;margin-top:50px">'
      '<div id="c" style="width:10px;height:80px;align-self:safe end"></div>'
      '<div id="d" style="width:10px;height:20px;align-self:safe end"></div>'
      '</div></body>',
    );
    expect(doc.boxOf('a').y, 0);
    expect(doc.boxOf('b').y, 85);
    expect(doc.boxOf('c').y, 200);
    expect(doc.boxOf('d').y, 230);
  });
}
