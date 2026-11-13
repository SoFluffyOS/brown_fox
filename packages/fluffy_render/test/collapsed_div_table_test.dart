import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box set to display: table collapses its borders as a <table> does: it
// takes half of the widest border on each outer edge, and its cells stand
// on the grid lines, as Chrome lays them out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String body) => layoutHtml(
    '<!DOCTYPE html>$body',
    css:
        'body { margin: 0; font: 10px/20px Ahem } '
        '.c { display: table-cell; border: 2px solid; padding: 0 }',
  );

  test('a div table with cells straight in it', () {
    final doc = layout(
      '<div id="t" style="display:table;border-collapse:collapse">'
      '<div class="c" id="a">x</div>'
      '<div class="c" id="b" style="border-width:6px">y</div></div>',
    );
    expect(doc.boxOf('a').x, 1);
    expect(doc.boxOf('t').width, 1 + 14 + 16 + 3);
    expect(doc.boxOf('t').height, 3 + 26 + 3);
  });

  test('a div table with a row and a border of its own', () {
    final doc = layout(
      '<div id="t" style="display:table;border-collapse:collapse;'
      'border:4px solid"><div style="display:table-row">'
      '<div class="c" id="a">x</div></div></div>',
    );
    expect(doc.boxOf('a').x, 2);
    expect(doc.boxOf('t').width, 2 + 14 + 2);
  });

  test('an inline-table div collapses too', () {
    final doc = layout(
      '<div id="t" style="display:inline-table;border-collapse:collapse">'
      '<div class="c" id="a">x</div></div>',
    );
    expect(doc.boxOf('a').x, 1);
    expect(doc.boxOf('t').width, 1 + 12 + 1);
  });
}
