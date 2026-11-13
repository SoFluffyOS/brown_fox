import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// The label of an `<input>` button and the value of a field are shown and
/// measured in their `text-transform`, as Chrome shows them (the widths are
/// checked with tool/line_probe.sh, page buttons; the test font draws every
/// glyph alike, so here the text itself is checked).
void main() {
  test('each keyword gives the text Chrome shows', () {
    expect(
      TextTransform.apply('Submit Comment', Kw.uppercase),
      'SUBMIT COMMENT',
    );
    expect(
      TextTransform.apply('Submit Comment', Kw.lowercase),
      'submit comment',
    );
    expect(
      TextTransform.apply('two  words-here', Kw.capitalize),
      'Two  Words-Here',
    );
    expect(TextTransform.apply('Keep', Kw.none), 'Keep');
  });
}
