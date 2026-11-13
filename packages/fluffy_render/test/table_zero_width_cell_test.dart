import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A cell set to width: 0 sizes its column to its min-content width, its
// padding included, as Chrome does with any fixed width: the column keeps
// that width while the others take what a wider table gives. Letters 10px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String table) => layoutHtml(
    '<!DOCTYPE html>$table',
    css:
        'body { margin: 0 } table { border-spacing: 0; '
        'font: 10px/20px Ahem } td { padding: 0 2px }',
  );

  test('a width: 0 cell is as wide as its longest word', () {
    final doc = layout(
      '<table><tr><td id="z" style="width:0">zz zzz</td>'
      '<td id="b">b</td></tr></table>',
    );
    expect(doc.boxOf('z').width, 34);
    expect(doc.boxOf('b').x, 34);
  });

  test('a wider table gives the rest to the other columns', () {
    final doc = layout(
      '<table style="width:200px"><tr><td id="z" style="width:0">zzz</td>'
      '<td id="b">b</td></tr></table>',
    );
    expect(doc.boxOf('z').width, 34);
    expect(doc.boxOf('b').width, 166);
  });

  test('without padding it is its content alone', () {
    final doc = layout(
      '<table><tr><td id="z" style="width:0;padding:0">zz</td>'
      '<td>b</td></tr></table>',
    );
    expect(doc.boxOf('z').width, 20);
  });
}
