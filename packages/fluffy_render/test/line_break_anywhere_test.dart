import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `line-break: anywhere` lets a line break between any two characters, as
// `word-break: break-all` does, so a word too long for its line breaks to
// fit it, as Chrome lays it out; it was dropped as unknown.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a long word breaks anywhere', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="width:60px;line-break:anywhere">'
      'abcdefghijklmnop</div>'
      '<div id="b" style="width:60px;line-break:loose">'
      'abcdefghijklmnop</div></body>',
    );
    expect(doc.boxOf('a').height, 30);
    expect(doc.boxOf('b').height, 10);
  });
}
