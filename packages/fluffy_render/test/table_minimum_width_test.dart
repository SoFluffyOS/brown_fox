import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table is never narrower than its columns need, whatever its width: a
// cell holding one asks for that much room, and a flex container that
// gives it less does not squeeze it (numbers from headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a table asks a cell for the room its columns need', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<table style="width:100%"><tr><td id="a" style="width:200px">'
      '<table style="width:200px"><tr><td><img width="250" height="5">'
      '</td></tr></table></td><td>x</td></tr></table>'
      '<div style="display:flex"><table id="b" style="width:20px"><tr><td>'
      '<img width="100" height="5"></td></tr></table></div>',
    );
    expect(doc.boxOf('a').width, 258);
    expect(doc.boxOf('b').width, 106);
  });
}
