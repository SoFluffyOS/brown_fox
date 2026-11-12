import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An automatic margin across a flex line takes the room the item leaves
// before align-self is looked at: an item with only margin-bottom: auto
// stands at the top of its line whatever align-self says. The numbers are
// headless Chrome's.
void main() {
  test('margin-bottom: auto wins over align-self: flex-end', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:300px;height:80px">'
      '<div id="q1" style="width:60px;height:30px;margin-bottom:auto;'
      'align-self:flex-end"></div><div id="q2" style="width:60px;'
      'height:30px;margin-top:auto;align-self:flex-start"></div></div>',
    );
    expect(doc.boxOf('q1').y, 0);
    expect(doc.boxOf('q2').y, 50);
  });
}
