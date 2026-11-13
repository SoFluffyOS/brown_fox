import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int at(FluffyDocument doc, double x, double y, {double scroll = 0}) =>
      InteractionController(doc).hitTest(x, y, scroll);

  test('an absolute child below its parent receives the pointer', () {
    final doc = layoutHtml(
      '<div id="p" style="position:relative;height:20px">'
      '<div id="c" style="position:absolute;top:100px;left:0;width:50px;'
      'height:50px"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 120), doc.byId('c'));
  });

  test('an absolute child above and left of its parent receives it', () {
    final doc = layoutHtml(
      '<div style="height:200px"></div>'
      '<div id="p" style="position:relative;margin-left:100px;height:20px;'
      'width:20px"><div id="c" style="position:absolute;top:-50px;left:-60px;'
      'width:40px;height:40px"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 50, 160), doc.byId('c'));
  });

  test('a button over a body with the default margin is hit', () {
    final doc = layoutHtml(
      '<button id="b" style="position:absolute;left:20px;top:20px;width:200px;'
      'height:40px;z-index:10">Click</button><p style="margin:0 20px;'
      'padding-top:70px">0</p><ul style="margin:8px 20px"><li>a</li></ul>',
    );
    expect(at(doc, 120, 40), doc.byId('b'));
  });

  test('a clipping parent hides a child outside it', () {
    final doc = layoutHtml(
      '<div id="p" style="position:relative;height:20px;overflow:hidden">'
      '<div id="c" style="position:absolute;top:100px;width:50px;'
      'height:50px"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 120), isNot(doc.byId('c')));
  });

  test('a clipping box clips at its padding box, its border is its own', () {
    // Chrome hits the box in its border, not what overflows under it
    // (probe t964 i / k / l).
    final doc = layoutHtml(
      '<div id="h" style="overflow:hidden;border:15px solid;width:70px;'
      'height:70px"><div id="hc" style="width:200px;height:200px"></div>'
      '</div><div id="k" style="overflow:hidden;border:15px solid;'
      'width:70px;height:70px;position:relative"><div id="kc" '
      'style="position:absolute;left:-30px;top:-30px;width:200px;'
      'height:200px"></div></div><div id="l" style="overflow-x:hidden;'
      'border:15px solid;width:70px;height:70px"><div id="lc" '
      'style="width:200px;height:200px"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 90, 50), doc.byId('h'));
    expect(at(doc, 20, 20), doc.byId('hc'));
    expect(at(doc, 5, 105), doc.byId('k'));
    expect(at(doc, 20, 120), doc.byId('kc'));
    expect(at(doc, 90, 250), doc.byId('l'));
    expect(at(doc, 50, 290), doc.byId('l'));
  });

  test('a fixed child outside its parent is hit at its viewport spot', () {
    final doc = layoutHtml(
      '<div style="height:3000px"><div id="p" style="height:10px">'
      '<div id="f" style="position:fixed;top:300px;left:0;width:50px;'
      'height:50px"></div></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 320, scroll: 1000), doc.byId('f'));
  });

  test('a fixed child of a footer far below the view is hit', () {
    final rows = List.filled(120, '<p style="margin:0;height:30px">row</p>');
    final doc = layoutHtml(
      '${rows.join()}<footer style="height:20px"><div id="f" '
      'style="position:fixed;top:0;left:0;width:50px;height:50px"></div>'
      '</footer>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 30), doc.byId('f'));
    expect(at(doc, 10, 30, scroll: 900), doc.byId('f'));
  });

  test('pointer-events none lets the pointer through an overflow child', () {
    final doc = layoutHtml(
      '<div id="p" style="position:relative;height:300px">'
      '<div id="c" style="position:absolute;top:100px;width:50px;'
      'height:50px;pointer-events:none"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 120), doc.byId('p'));
  });

  test('a higher z-index wins over an overflow sibling', () {
    final doc = layoutHtml(
      '<div id="p" style="position:relative;height:20px">'
      '<div id="a" style="position:absolute;top:100px;width:50px;height:50px;'
      'z-index:5"></div>'
      '<div id="b" style="position:absolute;top:100px;width:50px;height:50px;'
      'z-index:1"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 120), doc.byId('a'));
  });

  test('a transformed child moved out of its parent is hit', () {
    final doc = layoutHtml(
      '<div id="p" style="height:20px;width:20px"><div id="c" '
      'style="width:50px;height:50px;transform:translate(0,200px)"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(at(doc, 10, 220), doc.byId('c'));
  });

  test(
    'a fixed child inside a parent scrolled out of view still paints',
    () async {
      final doc = layoutHtml(
        '<div style="height:2000px"><div style="height:10px"><div '
        'style="position:fixed;top:0;left:0;width:50px;height:50px;'
        'background:#f00"></div></div></div>',
        css: 'body { margin: 0 }',
      );
      final px = await renderPixels(
        doc,
        width: 100,
        height: 100,
        scrollY: 500,
        showScrollbars: false,
      );
      expect(px.at(10, 10), 0xFFFF0000);
    },
  );

  test(
    'a child moved above its parent paints when the parent is below',
    () async {
      final doc = layoutHtml(
        '<div style="height:1000px"></div><div style="height:10px;'
        'position:relative"><div style="position:absolute;top:-400px;left:0;'
        'width:50px;height:50px;background:#00f"></div></div>',
        css: 'body { margin: 0 }',
      );
      final px = await renderPixels(
        doc,
        width: 100,
        height: 100,
        scrollY: 600,
        showScrollbars: false,
      );
      expect(px.at(10, 10), 0xFF0000FF);
    },
  );

  test('a fixed banner in a footer far below the view still paints', () async {
    final rows = List.filled(120, '<p style="margin:0;height:30px">row</p>');
    final doc = layoutHtml(
      '${rows.join()}<footer style="height:20px"><div style="position:fixed;'
      'top:0;left:0;width:50px;height:50px;background:#0a0"></div></footer>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(
      doc,
      width: 100,
      height: 100,
      showScrollbars: false,
    );
    expect(px.at(10, 10), 0xFF00AA00);
  });
}
