import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A text field, an input button or a select the page gives a height centres
// its line of text in the content box that height makes, above or below
// where one line would put it, and stands on that text's baseline among the
// boxes of its line, as Chrome places it (a 40px search field beside a
// label). Ahem is 20px tall at 20px with its baseline 16px down, so the
// text of a 60px field stands 36px below its top and of a 10px one 11px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'input, select { padding: 0; border: 0; margin: 0; font: 20px Ahem;'
      ' box-sizing: content-box }'
      ' .m { display: inline-block; width: 4px; height: 4px }';

  /// How far below the top of control [id] the line's baseline is: the
  /// bottom of the 4px box before it.
  double baselineBelow(String html, String id) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:20px/20px Ahem">$html',
      css: css,
    );
    return doc.boxOf('m').y + 4 - doc.boxOf(id).y;
  }

  test('a taller text field stands on the middle of its content box', () {
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><input id="a" '
            'style="height:60px"></div>',
        'a',
      ),
      closeTo(36, 0.5),
    );
  });

  test('a shorter text field stands its text above its top padding', () {
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><input id="a" '
            'style="height:10px;padding-top:30px"></div>',
        'a',
      ),
      closeTo(41, 0.5),
    );
  });

  test('an input button and a select centre their text in a set height', () {
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><input id="a" type="submit" '
            'value="go" style="height:60px;border:0"></div>',
        'a',
      ),
      closeTo(36, 0.5),
    );
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><select id="a" '
            'style="height:60px"><option>o</option></select></div>',
        'a',
      ),
      closeTo(36, 0.5),
    );
  });

  test('a field of its own height keeps its baseline', () {
    expect(
      baselineBelow(
        '<div><span class="m" id="m"></span><input id="a"></div>',
        'a',
      ),
      closeTo(16, 0.5),
    );
  });
}
