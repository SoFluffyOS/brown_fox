import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text with no space breaks after a question mark before a letter, as in a
/// URL with a query, and not after an exclamation mark, as Chrome breaks it
/// (probe t919). Ahem letters are 10px wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a narrow box breaks a query after its question mark', () {
    final laid = layoutHtml(
      '<div id="d" style="width:10px;font:10px/10px Ahem">XX?XX</div>',
    );
    expect(laid.boxOf('d').height, 20);
  });

  test('min-content counts the pieces on either side of a question mark', () {
    final laid = layoutHtml(
      '<div style="font:10px/10px Ahem"><div id="q" style="width:min-content">'
      'page?id=12</div><div id="e" style="width:min-content">XX!XX</div>'
      '</div>',
    );
    expect(laid.boxOf('q').width, 50);
    expect(laid.boxOf('e').width, 50);
  });
}
