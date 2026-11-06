import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The height of a table is the least it takes, as in Chrome: content that
/// is no table part, in the anonymous row around it, grows it (checked
/// with tool/line_probe.sh, page floatmargins).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a table of 20px holding 50px of content is 50px tall', () {
    final page = layoutHtml(
      '<div id="t" style="display:table;height:20px">'
      '<div style="width:10px;height:50px"></div></div>'
      '<div id="n" style="height:5px"></div>',
    );
    expect(page.boxOf('t').height, 50);
    expect(page.boxOf('n').y, 50);
  });

  test('a taller height still stands', () {
    final page = layoutHtml(
      '<div id="t" style="display:table;height:80px">'
      '<div style="width:10px;height:50px"></div></div>',
    );
    expect(page.boxOf('t').height, 80);
  });
}
