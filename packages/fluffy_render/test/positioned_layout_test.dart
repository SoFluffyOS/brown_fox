import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('absolute', () {
    test('a picture between its insets keeps its own size, centred by auto '
        'margins', () {
      final doc = layoutHtml(
        '<div style="position:relative;width:600px;height:400px">'
        '<svg id="b" viewBox="0 0 200 100" '
        'style="position:absolute;inset:0;margin:auto"></svg>'
        '<svg id="d" style="position:absolute;inset:0;margin:auto"></svg>'
        '<img id="e" width="50" height="20" '
        'style="position:absolute;inset:0;margin:auto"></div>',
      );
      expect(doc.rect('b'), [0, 50, 600, 300]);
      expect(doc.rect('d'), [150, 125, 300, 150]);
      expect(doc.rect('e'), [275, 190, 50, 20]);
    });

    test('offsets from the nearest positioned ancestor', () {
      final doc = layoutHtml(
        '<div style="height:50px"></div><div id="c" style="position:relative;margin-left:20px;height:100px">'
        '<div id="a" style="position:absolute;top:10px;left:15px;width:30px;height:20px"></div></div>',
      );
      expect(doc.rect('a'), [35, 60, 30, 20]);
    });

    test('right and bottom anchor to the far edges', () {
      final doc = layoutHtml(
        '<div id="c" style="position:relative;width:200px;height:100px">'
        '<div id="a" style="position:absolute;right:10px;bottom:5px;width:30px;height:20px"></div></div>',
      );
      expect(doc.rect('a'), [160, 75, 30, 20]);
    });

    test('left and right with auto width stretch', () {
      final doc = layoutHtml(
        '<div id="c" style="position:relative;width:200px;height:100px">'
        '<div id="a" style="position:absolute;left:10px;right:20px;top:0;height:10px"></div></div>',
      );
      expect(doc.boxOf('a').width, 170);
    });

    test('top and bottom with auto height stretch', () {
      final doc = layoutHtml(
        '<div id="c" style="position:relative;width:200px;height:100px">'
        '<div id="a" style="position:absolute;left:0;top:10px;bottom:20px;width:5px"></div></div>',
      );
      expect(doc.boxOf('a').height, 70);
    });

    test('a ratio keeps the height of a box set between two insets', () {
      final doc = layoutHtml(
        '<div id="c" style="position:relative;width:400px;height:300px">'
        '<div id="a" style="position:absolute;inset:0;margin:auto;'
        'width:100px;aspect-ratio:1"></div></div>',
      );
      expect(doc.rect('a'), [150, 100, 100, 100]);
    });

    test('auto margins centre a box between top and bottom', () {
      final doc = layoutHtml(
        '<div id="c" style="position:relative;width:200px;height:100px">'
        '<div id="a" style="position:absolute;top:0;bottom:0;left:0;'
        'margin:auto 0;width:20px;height:40px"></div></div>',
      );
      expect(doc.rect('a'), [0, 30, 20, 40]);
    });

    test('auto width shrinks to the content', () {
      final doc = layoutHtml(
        '<div style="position:relative"><div id="a" style="position:absolute;top:0;left:0">abc</div></div>',
      );
      expect(doc.boxOf('a').width, 30);
    });

    test('does not take part in normal flow', () {
      final doc = layoutHtml(
        '<div id="p" style="position:relative"><div style="position:absolute;width:100px;height:100px"></div><div id="n" style="height:10px"></div></div>',
      );
      expect(doc.boxOf('p').height, 10);
    });

    test('static position when no offsets are given', () {
      final doc = layoutHtml(
        '<div style="height:10px"></div><div style="padding:5px"><div id="a" style="position:absolute;width:10px;height:10px"></div></div>',
      );
      expect(doc.boxOf('a').x, 5);
      expect(doc.boxOf('a').y, 15);
    });

    test('percent offsets resolve against the container', () {
      final doc = layoutHtml(
        '<div style="position:relative;width:200px;height:100px"><div id="a" style="position:absolute;left:50%;top:50%;width:10px;height:10px"></div></div>',
      );
      expect(doc.rect('a'), [100, 50, 10, 10]);
    });

    test('with no positioned ancestor it uses the viewport', () {
      final doc = layoutHtml(
        '<div style="margin-left:30px"><div id="a" style="position:absolute;right:0;top:0;width:10px;height:10px"></div></div>',
        width: 400,
      );
      expect(doc.rect('a'), [390, 0, 10, 10]);
    });

    test('nested absolute boxes resolve against their parents', () {
      final doc = layoutHtml(
        '<div id="o" style="position:absolute;left:10px;top:10px;width:100px;height:100px">'
        '<div id="i" style="position:absolute;left:5px;top:5px;width:10px;height:10px"></div></div>',
      );
      expect(doc.rect('i'), [15, 15, 10, 10]);
    });
  });

  group('relative and fixed', () {
    test('relative shifts visually but keeps the flow', () {
      final doc = layoutHtml(
        '<div id="a" style="position:relative;left:10px;top:5px;height:20px"></div><div id="b" style="height:10px"></div>',
      );
      expect(doc.boxOf('a').x, 0);
      expect(doc.boxOf('b').y, 20);
      expect(doc.layout.store.offsetX[doc.byId('a')], 10);
      expect(doc.layout.store.offsetY[doc.byId('a')], 5);
    });

    test('fixed positions against the viewport', () {
      final doc = layoutHtml(
        '<div style="height:1000px"></div><div id="f" style="position:fixed;bottom:0;left:0;width:50px;height:20px"></div>',
        height: 600,
      );
      expect(doc.rect('f'), [0, 580, 50, 20]);
    });
  });
}
