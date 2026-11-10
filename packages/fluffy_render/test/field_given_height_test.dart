import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A text field the page gives a height, even one that falls back to auto
// as a percentage of a block without a height does, sets its editor on
// the font's own line height rather than its `line-height`: it is as tall
// as with `line-height: normal`, as Chrome sizes it (allbirds' email
// field, `height: 100%` in a flex row, 42px for 46). With no height, or
// an intrinsic one, it keeps its line height. The sizes are Chrome's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a field given a height that falls back to auto takes the font '
      'line height', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/40px Ahem">'
      '<input id="a">'
      '<input id="b" style="line-height:normal">'
      '<input id="c" style="height:100%">'
      '<input id="d" style="height:calc(100% + 0px)">'
      '<input id="e" type="number" style="height:100%">'
      '<input id="f" style="height:fit-content">'
      '<div style="height:100px"><input id="g" style="height:100%"></div>',
      css:
          'input { display: block; box-sizing: content-box; padding: 0;'
          ' border: 0; margin: 0; font: inherit }',
    );
    final normal = doc.boxOf('b').height;
    expect(
      [
        for (final id in ['a', 'c', 'd', 'e', 'f', 'g']) doc.boxOf(id).height,
      ],
      [40, normal, normal, normal, 40, 100],
    );
    expect(normal, lessThan(40));
  });
}
