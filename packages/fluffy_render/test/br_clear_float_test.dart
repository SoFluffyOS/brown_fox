import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A float after a <br> that clears starts below the floats it clears, as
// in Chrome: a column of floats each followed by <br style="clear:both">
// stood in a row.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a float after a clearing break goes below the floats', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="w"><div id="a" style="float:left;width:50px;height:30px">'
      '</div><br style="clear:both"><div id="b" style="float:left;'
      'width:50px;height:30px"></div><br style="clear:both"></div></body>',
    );
    expect(doc.rect('b'), [0, 30, 50, 30]);
    expect(doc.boxOf('w').height, 60);
  });
}
