import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A float after the content of a line that has room for it stands at the
// start of that line, and the line starts past it (geometry checked
// against headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a left float after an inline block pushes it right', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>b{display:inline-block;width:50px;'
      'height:10px}i{float:left;width:30px;height:30px}</style>'
      '<div><b id="b"></b><i id="f"></i></div>',
    );
    expect(doc.rect('f')[0], 0);
    expect(doc.rect('b')[0], 30);
  });
}
