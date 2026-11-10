import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A text field the page gives a fixed height keeps its editor on its
// line height: a 26px field on a 26px line stands on the same baseline as
// before, at the top of its line, as Chrome places it (yahoojp's search
// field). Only a percentage height that falls back to auto sets the
// editor on the font's own line height.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a field of a fixed height keeps its line height', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:12px/20px Ahem">'
      '<div id="d"><input id="a" style="box-sizing:border-box;'
      'border:1px solid;padding:0;font:inherit;line-height:26px;'
      'height:26px"></div>',
    );
    expect(doc.boxOf('a').y, 0);
    expect(doc.boxOf('d').height, 26);
  });
}
