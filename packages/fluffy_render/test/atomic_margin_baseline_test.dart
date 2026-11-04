import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A picture or an inline block without lines stands on the baseline by its
// bottom margin edge, so a bottom margin lifts it and the line keeps the
// descent of its text below (gov.uk's footer crown, margin-bottom: 25px,
// left its line 55px tall where Chrome has 61).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a bottom margin lifts an atomic box above the descent', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:20px/20px Ahem">'
      '<div id="a"><img width="10" height="30" style="margin-bottom:25px">'
      '</div><div id="b"><span style="display:inline-block;width:10px;'
      'height:30px;margin-bottom:25px"></span></div></body>',
    );
    expect(doc.boxOf('a').height, 59);
    expect(doc.boxOf('b').height, 59);
  });
}
