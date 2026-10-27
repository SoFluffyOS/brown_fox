import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// CSS 2.1 Appendix E: in-flow content first, then positioned boxes with
/// `z-index: auto` or `0` and boxes that make a stacking context of their own,
/// in tree order, then positive `z-index`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const green = 0xFF00FF00;
  const square = 'width:60px;height:60px';

  int hit(FluffyDocument doc, double x, double y) =>
      InteractionController(doc).hitTest(x, y, 0);

  Future<int> colorAt(String html, int x, int y) async {
    final doc = layoutHtml(html, css: 'body { margin: 0 }');
    final px = await renderPixels(doc, width: 100, height: 100);
    return px.at(x, y);
  }

  test('a relative box after an absolute one paints over it', () async {
    const html =
        '<div style="position:relative">'
        '<div id="a" style="position:absolute;left:0;top:0;$square;'
        'background:#f00"></div>'
        '<div id="r" style="position:relative;$square;background:#00f">'
        '</div></div>';
    expect(await colorAt(html, 30, 30), blue);
    final doc = layoutHtml(html, css: 'body { margin: 0 }');
    expect(hit(doc, 30, 30), doc.byId('r'));
  });

  test('an absolute box after a relative one paints over it', () async {
    const html =
        '<div style="position:relative">'
        '<div style="position:relative;$square;background:#00f"></div>'
        '<div id="a" style="position:absolute;left:0;top:0;$square;'
        'background:#f00"></div></div>';
    expect(await colorAt(html, 30, 30), red);
    final doc = layoutHtml(html, css: 'body { margin: 0 }');
    expect(hit(doc, 30, 30), doc.byId('a'));
  });

  test('an absolute box inside an earlier relative one stays under a later '
      'relative sibling', () async {
    const html =
        '<div style="position:relative;height:0">'
        '<div style="position:absolute;left:0;top:0;$square;background:#f00">'
        '</div></div>'
        '<div id="r" style="position:relative;$square;background:#00f"></div>';
    expect(await colorAt(html, 30, 30), blue);
    final doc = layoutHtml(html, css: 'body { margin: 0 }');
    expect(hit(doc, 30, 30), doc.byId('r'));
  });

  test('a positioned box paints over a later in-flow block', () async {
    const html =
        '<div style="position:relative;$square;background:#f00"></div>'
        '<div id="b" style="$square;margin-top:-60px;background:#00f"></div>';
    expect(await colorAt(html, 30, 30), red);
  });

  test('opacity makes a stacking context painted with positioned boxes, '
      'over later in-flow blocks', () async {
    const html =
        '<div style="opacity:0.99;$square;background:#f00"></div>'
        '<div style="$square;margin-top:-60px;background:#00f"></div>';
    final color = await colorAt(html, 30, 30);
    expect(color >> 16 & 0xFF, greaterThan(0xF0));
    expect(color & 0xFF, lessThan(0x10));
  });

  for (final (name, declaration) in const [
    ('isolation: isolate', 'isolation:isolate'),
    ('will-change: opacity', 'will-change:opacity'),
    ('contain: paint', 'contain:paint'),
  ]) {
    test('$name makes a stacking context painted over later in-flow '
        'blocks', () async {
      final html =
          '<div style="$declaration;$square;background:#f00"></div>'
          '<div style="$square;margin-top:-60px;background:#00f"></div>';
      expect(await colorAt(html, 30, 30), red);
    });
  }

  test('will-change and contain without a property that stacks leave a box '
      'in the flow', () async {
    const html =
        '<div style="will-change:scroll-position;contain:size;$square;'
        'background:#f00"></div>'
        '<div style="$square;margin-top:-60px;background:#00f"></div>';
    expect(await colorAt(html, 30, 30), blue);
  });

  test('a transformed box paints after a later relative sibling only by tree '
      'order', () async {
    const html =
        '<div style="transform:translateX(0);$square;background:#f00"></div>'
        '<div style="position:relative;$square;margin-top:-60px;'
        'background:#00f"></div>';
    expect(await colorAt(html, 30, 30), blue);
  });

  test('z-index on a flex item stacks it without position', () async {
    const html =
        '<div style="display:flex">'
        '<div style="z-index:1;$square;background:#f00"></div>'
        '<div style="position:relative;$square;margin-left:-60px;'
        'background:#00f"></div></div>';
    expect(await colorAt(html, 30, 30), red);
  });

  test('a z-index on a static block does nothing', () async {
    const html =
        '<div style="z-index:5;$square;background:#f00"></div>'
        '<div style="position:relative;$square;margin-top:-60px;'
        'background:#00f"></div>';
    expect(await colorAt(html, 30, 30), blue);
  });

  test('a fixed box is a stacking context: a child with a high z-index stays '
      'under a later sibling with a low one', () async {
    const html =
        '<div style="position:fixed;left:0;top:0;$square">'
        '<div style="position:absolute;left:0;top:0;$square;z-index:9;'
        'background:#f00"></div></div>'
        '<div style="position:absolute;left:0;top:0;$square;z-index:1;'
        'background:#00f"></div>';
    expect(await colorAt(html, 30, 30), blue);
  });

  test('a relative box in a scrolled box moves with its scroll and stays in '
      'its clip', () async {
    final doc = layoutHtml(
      '<div id="s" style="overflow:hidden;width:80px;height:80px">'
      '<div style="height:40px"></div>'
      '<div style="position:relative;$square;background:#f00"></div>'
      '<div style="height:200px"></div></div>',
      css: 'body { margin: 0 }',
    );
    doc.pump(100, 100);
    doc.layout.setScroll(doc.byId('s'), 0, 10);
    final px = await renderPixels(doc, width: 100, height: 100);
    // Scrolled from 40 to 30, and cut at the box's bottom, 80.
    expect(px.at(30, 25), 0xFFFFFFFF);
    expect(px.at(30, 35), red);
    expect(px.at(30, 75), red);
    expect(px.at(30, 85), 0xFFFFFFFF);
  });

  test('an absolute box positioned outside a clipping box is not clipped by '
      'it', () async {
    const html =
        '<div style="position:relative">'
        '<div style="overflow:hidden;width:20px;height:20px">'
        '<div style="position:absolute;left:30px;top:30px;width:40px;'
        'height:40px;background:#0f0"></div></div></div>';
    expect(await colorAt(html, 50, 50), green);
  });

  test('a relative box with a negative z-index child in a clipping box puts '
      'the child under in-flow content of the stacking context', () async {
    const html =
        '<div style="position:relative;z-index:0">'
        '<div style="overflow:hidden;width:80px;height:80px">'
        '<div style="position:absolute;left:0;top:0;$square;z-index:-1;'
        'background:#f00"></div></div>'
        '<div style="$square;margin-top:-80px;background:#00f"></div></div>';
    expect(await colorAt(html, 30, 30), blue);
  });

  test('a negative z-index inside a positioned box without one goes under '
      'that box\'s in-flow content', () async {
    const html =
        '<div style="position:relative">'
        '<div id="b" style="$square;margin:20px 0 0 30px;background:#00f">'
        '</div><div style="position:absolute;left:0;top:0;$square;'
        'z-index:-1;background:#f00"></div></div>';
    expect(await colorAt(html, 40, 30), blue);
    expect(await colorAt(html, 10, 30), red);
    final doc = layoutHtml(html, css: 'body { margin: 0 }');
    expect(hit(doc, 40, 30), doc.byId('b'));
  });

  test('a negative z-index inside a positioned clipping box goes under its '
      'background, cut to its clip', () async {
    const hidden =
        '<div style="position:relative;overflow:hidden;width:80px;'
        'height:80px;background:#0f0"><div style="position:absolute;'
        'left:10px;top:10px;$square;z-index:-1;background:#f00"></div></div>';
    expect(await colorAt(hidden, 30, 30), green);
    const clear =
        '<div style="position:relative;overflow:hidden;width:40px;'
        'height:40px"><div style="position:absolute;left:10px;top:10px;'
        '$square;z-index:-1;background:#f00"></div></div>';
    expect(await colorAt(clear, 30, 30), red);
    expect(await colorAt(clear, 50, 50), 0xFFFFFFFF);
  });

  test('a negative z-index box in a scrolled box that is no stacking context '
      'moves with the scroll and stays in its clip', () async {
    final doc = layoutHtml(
      '<div style="position:relative;z-index:0">'
      '<div id="s" style="position:relative;overflow:hidden;width:80px;'
      'height:80px;pointer-events:none"><div id="n" style="position:absolute;left:0;top:40px;$square;'
      'z-index:-1;pointer-events:auto;background:#f00"></div></div></div>',
      css: 'body { margin: 0 }',
    );
    doc.pump(100, 100);
    doc.layout.setScroll(doc.byId('s'), 0, 10);
    final px = await renderPixels(doc, width: 100, height: 100);
    // Scrolled from 40 to 30, and cut at the box's bottom, 80.
    expect(px.at(30, 25), 0xFFFFFFFF);
    expect(px.at(30, 35), red);
    expect(px.at(30, 75), red);
    expect(px.at(30, 85), 0xFFFFFFFF);
    // The pointer finds it where it is drawn.
    expect(hit(doc, 30, 35), doc.byId('n'));
    expect(hit(doc, 30, 75), doc.byId('n'));
    expect(hit(doc, 30, 25), isNot(doc.byId('n')));
  });

  test(
    'a negative z-index box inside two scrolled boxes follows both',
    () async {
      final doc = layoutHtml(
        '<div style="position:relative;z-index:0">'
        '<div id="a" style="position:relative;overflow:hidden;width:90px;'
        'height:90px"><div style="height:30px"></div>'
        '<div id="b" style="position:relative;overflow:hidden;width:90px;'
        'height:200px"><div style="position:absolute;left:0;top:20px;$square;'
        'z-index:-1;background:#f00"></div>'
        '<div style="height:300px"></div></div></div></div>',
        css: 'body { margin: 0 }',
      );
      doc.pump(100, 100);
      doc.layout.setScroll(doc.byId('a'), 0, 10);
      doc.layout.setScroll(doc.byId('b'), 0, 5);
      final px = await renderPixels(doc, width: 100, height: 100);
      // At 30 + 20 in the layout, less 10 and 5, and cut at 90.
      expect(px.at(30, 33), 0xFFFFFFFF);
      expect(px.at(30, 40), red);
      expect(px.at(30, 85), red);
      expect(px.at(30, 95), 0xFFFFFFFF);
    },
  );

  test('generated boxes keep their place in tree order after script edits '
      'the tree', () async {
    final doc = layoutHtml(
      '<div id="p" style="position:relative">'
      '<div id="c" style="position:relative;$square;background:#00f"></div>'
      '</div><div id="q" style="position:relative"></div>',
      css:
          'body { margin: 0 } #p::before, #q::after { content: ""; '
          'position: absolute; left: 0; top: 0; width: 60px; height: 60px; '
          'background: #f00 } #q::after { background: #0f0; top: 10px }',
    );
    // Moving the child to where it is leaves the nodes out of pre-order.
    doc.arena.appendChild(doc.byId('p'), doc.byId('c'));
    final px = await renderPixels(doc, width: 100, height: 100);
    expect(doc.arena.isLinear, isFalse);
    expect(px.at(30, 5), blue);
    expect(px.at(30, 75), green);
  });

  test('a ::before positioned box paints under the later positioned children '
      'of its element', () async {
    final doc = layoutHtml(
      '<div id="p" style="position:relative">'
      '<div style="position:relative;$square;background:#00f"></div></div>',
      css:
          'body { margin: 0 } #p::before { content: ""; position: absolute; '
          'left: 0; top: 0; width: 60px; height: 60px; background: #f00 }',
    );
    final px = await renderPixels(doc, width: 100, height: 100);
    expect(px.at(30, 30), blue);
  });
}
