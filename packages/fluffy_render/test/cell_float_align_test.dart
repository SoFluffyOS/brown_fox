import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A cell aligned to the middle of a taller row moves what it holds by half
// the room left, floats included (headless Chrome; freebsdforum's
// statistics, floated pairs in a cell with vertical-align: middle, stood
// half the cell lower than Chrome's).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('floats in a middle cell are centred with it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><table style="border-spacing:0"><tr>'
      '<td style="padding:0"><div style="height:100px;width:10px"></div></td>'
      '<td style="padding:0;vertical-align:middle"><div id="f" '
      'style="float:left;width:20px;height:40px"></div></td></tr></table>',
    );
    expect(doc.boxOf('f').y, 30);
  });
}
