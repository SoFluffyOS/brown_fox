import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The word joiner that keeps a/b together takes no letter spacing, as it
// draws nothing: it made the text wider than the width it was measured at,
// so github.com's CI/CD menu entry, letter-spaced in a box sized to it,
// wrapped after the slash.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('letter-spaced text with a slash fits the width it measures', () {
    for (final wrap in ['normal', 'anywhere']) {
      final doc = layoutHtml(
        '<!DOCTYPE html><body style="margin:0;font:16px/20px Ahem">'
        '<div style="width:200px;overflow-wrap:$wrap">'
        '<span id="s" style="display:inline-block;letter-spacing:0.24px">'
        'CI/CD</span><span id="t" style="display:inline-block;'
        'letter-spacing:0.24px">CI CD</span></div></body>',
      );
      expect(doc.boxOf('s').height, 20, reason: wrap);
      expect(doc.boxOf('s').width, doc.boxOf('t').width, reason: wrap);
    }
  });
}
