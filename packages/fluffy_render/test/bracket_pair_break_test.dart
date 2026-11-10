import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome lets a line wrap between a closing bracket and an opening one,
// as between the references of `WebAssembly[21][31]`, where the text
// engine keeps them together; the min-content width of a table column
// holding them was a reference too wide (Wikipedia's Dart article).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final pair in [')(', '](', ')[', '][', '}{']) {
    test('a line wraps between "$pair"', () {
      final doc = layoutHtml(
        '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
        '<div style="width:1px">'
        '<span id="s" style="display:inline-block">aa${pair}bb</span>'
        '</div></body>',
      );
      expect(doc.boxOf('s').width, 30);
      expect(doc.boxOf('s').height, 20);
    });
  }

  test('a line wraps between two references in their own elements', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:1px">'
      '<span id="s" style="display:inline-block">aa<b>[1]</b><b>[2]</b>'
      '</span></div></body>',
    );
    expect(doc.boxOf('s').width, 50);
    expect(doc.boxOf('s').height, 20);
  });
}
