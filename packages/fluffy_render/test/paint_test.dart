import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(
  String html, {
  String css = '',
  int width = 200,
  int height = 100,
  double scrollY = 0,
}) async {
  final doc = layoutHtml(
    html,
    css: css,
    width: width.toDouble(),
    height: height.toDouble(),
  );
  return renderPixels(doc, width: width, height: height, scrollY: scrollY);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('backgrounds and borders', () {
    test(
      'a grid item placed above an earlier one below the view is drawn',
      () async {
        final px = await render(
          '<div style="display:grid;grid-template-areas:\'top\' \'bottom\'">'
          '<div style="grid-area:bottom;height:20px;margin-top:500px"></div>'
          '<div style="grid-area:top;height:50px;background:#ff0000"></div></div>',
          css: 'body { margin: 0 }',
        );
        expect(px.at(10, 10), 0xFFFF0000);
      },
    );

    test('a disabled button draws its border as a fainter thin line', () async {
      final px = await render(
        '<button disabled style="width:40px;height:20px;margin:0"></button>',
        css: 'body { margin: 0 }',
      );
      final edge = px.at(0, 10);
      expect(edge, isNot(0xFF767676));
      expect(edge, isNot(0xFFFFFFFF));
      expect(px.at(1, 10), px.at(20, 10));
    });

    test('a button draws its 2px user-agent border as a thin line', () async {
      final px = await render(
        '<button style="width:40px;height:20px;margin:0"></button>',
        css: 'body { margin: 0 }',
      );
      expect(px.at(0, 10), 0xFF767676);
      expect(px.at(1, 10), 0xFFEFEFEF);
    });

    test('a button whose background the page sets draws its user-agent '
        'border as a square outset border, as Chrome draws a styled '
        'control', () async {
      for (final css in [
        'background:#fdffe3',
        'background-color:#efefef;background-image:linear-gradient(#fdffe3,#fdffe3)',
      ]) {
        final px = await render(
          '<button style="width:40px;height:20px;margin:0;$css"></button>',
          css: 'body { margin: 0 }',
        );
        // Shaded from ButtonBorder, black, as Chrome shades it.
        final left = px.at(0, 10);
        expect(left, px.at(1, 10), reason: css);
        expect(left, 0xFFA8A8A8, reason: css);
        expect(px.at(39, 10), 0xFF545454, reason: css);
        expect(px.at(0, 0), isNot(0xFFFFFFFF), reason: css);
        expect(px.at(5, 10), 0xFFFDFFE3, reason: css);
      }
    });

    test('a button with corners of its own draws its user-agent border as '
        'an outset border', () async {
      final px = await render(
        '<button style="width:40px;height:20px;margin:0;'
        'border-radius:4px"></button>',
        css: 'body { margin: 0 }',
      );
      expect(px.at(0, 10), 0xFFA8A8A8);
      expect(px.at(39, 10), 0xFF545454);
    });

    test('a button whose corners, border or background the page sets to '
        'the values of the sheet draws its user-agent border as an outset '
        'border, as Chrome counts any value the page sets', () async {
      for (final css in [
        'border-radius:0',
        'border-color:#767676',
        'background-color:#efefef',
      ]) {
        final px = await render(
          '<button style="width:40px;height:20px;margin:0;$css"></button>',
          css: 'body { margin: 0 }',
        );
        // The sheet's border is shaded from ButtonBorder, black; a grey
        // the page sets is shaded from that grey.
        final sheet = css != 'border-color:#767676';
        final light = px.at(0, 10);
        final dark = px.at(39, 10);
        if (sheet) {
          expect(light, 0xFFA8A8A8, reason: css);
          expect(dark, 0xFF545454, reason: css);
        } else {
          expect((light >> 16) & 0xFF, greaterThan(0xB0), reason: css);
          expect((dark >> 16) & 0xFF, lessThan(0x40), reason: css);
        }
      }
    });

    test('a native button keeps its rounded thin line', () async {
      final px = await render(
        '<button style="width:40px;height:20px;margin:0"></button>',
        css: 'body { margin: 0 }',
      );
      expect(px.at(0, 0), isNot(0xFF767676));
      expect(px.at(39, 10), 0xFF767676);
    });

    test('a text field whose background, corners or shadow the page sets '
        'draws its user-agent border as an inset border', () async {
      for (final css in [
        'background:#fdffe3',
        'border-radius:4px',
        'box-shadow:0 0 0 1px #ffffff',
      ]) {
        final px = await render(
          '<input style="width:40px;height:16px;margin:0;padding:0;$css">',
          css: 'body { margin: 0 }',
        );
        expect(px.at(0, 10), px.at(1, 10), reason: css);
        expect((px.at(0, 10) >> 16) & 0xFF, lessThan(0x40), reason: css);
        expect((px.at(43, 10) >> 16) & 0xFF, greaterThan(0xB0), reason: css);
      }
    });

    test('a background fills its box', () async {
      final px = await render(
        '<div style="margin:10px 20px;width:50px;height:30px;background:#ff0000"></div>',
      );
      expect(px.at(30, 20), 0xFFFF0000);
      expect(px.at(69, 39), 0xFFFF0000);
      expect(px.at(15, 20), 0xFFFFFFFF);
      expect(px.at(30, 45), 0xFFFFFFFF);
    });

    test('the body background paints the whole canvas', () async {
      final px = await render(
        '<div style="margin-top:50px">x</div>',
        css: 'body { background: #00ff00 }',
      );
      expect(px.at(5, 5), 0xFF00FF00);
      expect(px.at(190, 95), 0xFF00FF00);
    });

    test('borders draw around the box', () async {
      final px = await render(
        '<div style="margin:10px;width:30px;height:20px;border:4px solid #0000ff"></div>',
      );
      expect(px.at(12, 25), 0xFF0000FF);
      expect(px.at(25, 11), 0xFF0000FF);
      expect(px.at(25, 25), 0xFFFFFFFF);
    });

    test('rounded corners leave the corner transparent', () async {
      final px = await render(
        '<div style="width:40px;height:40px;background:#000;border-radius:20px"></div>',
      );
      expect(px.at(20, 20), 0xFF000000);
      expect(px.at(1, 1), 0xFFFFFFFF);
    });

    test('opacity blends with the page', () async {
      final px = await render(
        '<div style="width:40px;height:40px;background:#000;opacity:0.5"></div>',
      );
      final color = px.at(20, 20);
      final red = (color >> 16) & 0xFF;
      expect(red, inInclusiveRange(120, 135));
    });
  });

  group('content', () {
    test('text leaves ink', () async {
      final px = await render('<p style="margin:0;font-size:20px">HHHH</p>');
      expect(px.inkIn(0, 0, 100, 20), greaterThan(100));
      expect(px.inkIn(120, 40, 200, 100), 0);
    });

    test('hidden overflow clips children', () async {
      final px = await render(
        '<div style="width:20px;height:20px;overflow:hidden"><div style="width:100px;height:100px;background:#f00"></div></div>',
      );
      expect(px.at(10, 10), 0xFFFF0000);
      expect(px.at(40, 10), 0xFFFFFFFF);
    });

    test('visibility hidden hides the box but not visible children', () async {
      final px = await render(
        '<div style="width:40px;height:40px;background:#f00;visibility:hidden"><div style="width:10px;height:10px;background:#00f;visibility:visible"></div></div>',
      );
      expect(px.at(30, 30), 0xFFFFFFFF);
      expect(px.at(5, 5), 0xFF0000FF);
    });

    test('inline element backgrounds paint behind text', () async {
      final px = await render(
        '<span style="background:#ff0">aaaa</span>',
        css: 'body { font-size: 20px } html { font-size: 20px }',
      );
      expect(px.at(40, 10), isNot(0xFFFFFFFF));
    });

    test('list markers appear left of items', () async {
      final px = await render(
        '<ul style="margin:0;padding-left:40px"><li style="font-size:20px">item</li></ul>',
      );
      expect(px.inkIn(10, 0, 38, 25), greaterThan(5));
    });

    test(
      'a list item that hides its overflow cuts away its outside marker',
      () async {
        final px = await render(
          '<ul style="margin:0;padding-left:40px"><li style="font-size:20px;'
          'overflow:hidden">item</li></ul>',
        );
        expect(px.inkIn(10, 0, 38, 25), 0);
      },
    );

    test('checkboxes and inputs draw their controls', () async {
      final px = await render(
        '<input type="checkbox" checked style="margin:0">',
      );
      expect(px.at(3, 3), 0xFF0075FF);
    });
  });

  group('stacking', () {
    test('absolute boxes paint over normal flow', () async {
      final px = await render(
        '<div style="width:100px;height:100px;background:#f00"></div>'
        '<div style="position:absolute;left:10px;top:10px;width:20px;height:20px;background:#00f"></div>',
      );
      expect(px.at(15, 15), 0xFF0000FF);
      expect(px.at(50, 50), 0xFFFF0000);
    });

    test('z-index orders positioned boxes', () async {
      final px = await render(
        '<div style="position:absolute;left:0;top:0;width:50px;height:50px;background:#f00;z-index:2"></div>'
        '<div style="position:absolute;left:0;top:0;width:50px;height:50px;background:#00f;z-index:1"></div>',
      );
      expect(px.at(10, 10), 0xFFFF0000);
    });

    test('fixed boxes stay put while scrolling', () async {
      final doc = layoutHtml(
        '<div style="height:1000px"></div><div style="position:fixed;left:0;top:0;width:30px;height:30px;background:#f00"></div>',
        width: 200,
        height: 100,
      );
      final px = await renderPixels(doc, width: 200, height: 100, scrollY: 300);
      expect(px.at(10, 10), 0xFFFF0000);
    });
  });

  group('culling', () {
    test('only the visible part of a long document is painted', () async {
      final rows = [
        for (var i = 0; i < 2000; i++) '<div style="height:20px">row $i</div>',
      ].join();
      final doc = layoutHtml(rows, width: 200, height: 100);
      await renderPixels(doc, width: 200, height: 100, scrollY: 20000);
      final painter = HtmlPainter(doc);
      painter.paint(
        _blackhole(),
        const Rect.fromLTWH(0, 20000, 200, 100),
      );
      expect(painter.boxesPainted, lessThan(30));
    });

    test('rows of baseline-aligned flex items are culled too', () {
      final rows = [
        for (var i = 0; i < 500; i++)
          '<div style="display:flex;flex-direction:column;height:20px">'
              '<div style="display:flex;align-items:baseline">'
              '<b>row</b><span>$i</span></div></div>',
      ].join();
      final doc = layoutHtml(rows, width: 200, height: 100);
      final painter = HtmlPainter(doc);
      painter.paint(_blackhole(), const Rect.fromLTWH(0, 5000, 200, 100));
      expect(painter.boxesPainted, lessThan(40));
    });
  });

  test('hidden inline text keeps its space but is not drawn', () async {
    final px = await render(
      '<p style="margin:0;font-size:20px">X<span style="visibility:hidden">X</span>'
      '<span style="visibility:hidden"><b style="visibility:visible">X</b></span></p>',
    );
    expect(px.at(10, 10), 0xFF000000);
    expect(px.at(30, 10), 0xFFFFFFFF);
    expect(px.at(50, 10), 0xFF000000);
  });

  test(
    'floats still paint when an in-flow box below the viewport precedes them',
    () async {
      final px = await render(
        '<div style="padding-top:1px"><div style="float:left;width:20px;height:20px;background:#ff0000"></div>'
        '<div style="clear:both;margin-top:300px;height:10px"></div></div>',
      );
      expect(px.at(5, 5), 0xFFFF0000);
    },
  );

  group('fixed boxes', () {
    // A 10px red box 5px from the bottom-right corner of the 200x100 viewport.
    const box =
        'position:fixed;right:5px;bottom:5px;width:10px;height:10px;background:#ff0000';

    test('inside a nested block they sit where the viewport says', () async {
      for (final extra in const ['', ';z-index:1']) {
        final px = await render(
          '<div style="height:30px"></div>'
          '<div><div style="height:20px"></div><div style="$box$extra"></div></div>',
        );
        expect(px.at(190, 90), 0xFFFF0000, reason: 'extra "$extra"');
        expect(px.at(190, 30), 0xFFFFFFFF, reason: 'extra "$extra"');
      }
    });

    test('inside a float they sit where the viewport says', () async {
      final px = await render(
        '<div style="height:30px"></div>'
        '<div><div style="float:left;width:100px"><div style="height:20px"></div>'
        '<div><div style="$box;z-index:1"></div></div></div></div>',
      );
      expect(px.at(190, 90), 0xFFFF0000);
    });
  });
}

Canvas _blackhole() => Canvas(PictureRecorder());
