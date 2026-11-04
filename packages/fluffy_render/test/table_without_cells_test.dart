import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table whose rows hold no cell has no columns, and Chrome applies no
// border spacing to it: it is 0 tall and its rows span it edge to edge.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a table without cells takes no border spacing', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<table id="t" style="width:100%"><tbody id="g"><tr></tr></tbody>'
      '</table></body>',
    );
    expect(doc.boxOf('t').height, 0);
    final group = ClientRects(doc.layout).of(doc.byId('g')).single;
    expect(group.left, 0);
    expect(group.width, doc.boxOf('t').width);
  });
}
