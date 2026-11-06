import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A block holding nothing but floats collapses through as an empty block
/// does, as in Chrome: its floats stand below the margins met before them,
/// and the margins after it collapse with those (checked with
/// tool/line_probe.sh, page floatmargins).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the margin after a block of floats collapses with the one before', () {
    final page = layoutHtml(
      '<div style="height:30px;margin-bottom:20px"></div>'
      '<div id="w"> <div id="f" style="float:left;margin:9px 0;width:100px;'
      'height:50px"></div> </div>'
      '<div id="h" style="margin-top:36px;height:10px"></div>',
    );
    expect(page.boxOf('w').y, 50);
    expect(page.boxOf('f').y, 59);
    expect(page.boxOf('h').y, 66);
  });
}
