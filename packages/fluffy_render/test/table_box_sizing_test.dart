import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table sizes the box its box-sizing names, as any box: <table> sizes its
// border box only because the user agent sheet says so, and a div set to
// display: table sizes its content box, as Chrome lays them out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String body) => layoutHtml(
    '<!DOCTYPE html>$body',
    css:
        'body { margin: 0; font: 10px/20px Ahem } '
        '.c { display: table-cell }',
  );

  test('a display: table div adds its padding and border to its width', () {
    final doc = layout(
      '<div id="t" style="display:table;width:200px;padding:10px;'
      'border:3px solid"><div class="c" id="c">x</div></div>',
    );
    expect(doc.boxOf('t').width, 226);
    expect(doc.boxOf('c').width, 200);
  });

  test('and to its height and min-width', () {
    final doc = layout(
      '<div id="t" style="display:table;height:60px;padding:5px">'
      '<div class="c">x</div></div>'
      '<div id="m" style="display:table;min-width:150px;padding:5px">'
      '<div class="c">x</div></div>',
    );
    expect(doc.boxOf('t').height, 70);
    expect(doc.boxOf('m').width, 160);
  });

  test('a table set to content-box sizes its content box', () {
    final doc = layout(
      '<table id="t" style="width:200px;padding:10px;border-spacing:0;'
      'box-sizing:content-box"><tr><td id="c" style="padding:0">x</td>'
      '</tr></table>',
    );
    expect(doc.boxOf('t').width, 220);
    expect(doc.boxOf('c').width, 200);
  });

  test('a table keeps sizing its border box by default', () {
    final doc = layout(
      '<table id="t" style="width:200px;padding:10px;border-spacing:0">'
      '<tr><td id="c" style="padding:0">x</td></tr></table>',
    );
    expect(doc.boxOf('t').width, 200);
    expect(doc.boxOf('c').width, 180);
  });
}
