import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A float met after the last text of a line stands on that line when it
/// fits, and the line is aligned in the room it leaves, as in Chrome
/// (checked with tool/line_probe.sh, page floatlate).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'font:10px/10px Ahem';
  const box =
      '<span id="b" style="display:inline-block;width:150px;height:20px">'
      '</span>';
  const right = '<div style="float:right;width:90px;height:30px"></div>';
  const left = '<div style="float:left;width:40px;height:30px"></div>';

  double xOf(String html) => layoutHtml(html).boxOf('b').x;

  test('a line aligned right stands left of a float after it', () {
    expect(
      xOf('<div style="width:500px;text-align:right;$font">$box$right</div>'),
      260,
    );
  });

  test('a centred line is centred in the room the float leaves', () {
    expect(
      xOf('<div style="width:500px;text-align:center;$font">$box$right</div>'),
      130,
    );
  });

  test('a line aligned left starts after a left float met after it, and one '
      'aligned right keeps its right end', () {
    expect(xOf('<div style="width:500px;$font">$box$left</div>'), 40);
    expect(
      xOf('<div style="width:500px;text-align:right;$font">$box$left</div>'),
      350,
    );
  });
}
