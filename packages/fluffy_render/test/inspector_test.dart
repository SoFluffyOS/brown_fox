import 'dart:ui';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const html =
    '<div id="a"><p id="p">hello <b id="b">bold</b> text</p><span id="s">x</span></div>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('source map', () {
    test('finds the deepest element at an offset', () {
      final doc = layoutHtml(html);
      final map = SourceMap(doc.arena, doc.parsed?.bufferId ?? 0);
      expect(map.elementAt(html.indexOf('bold')), doc.byId('b'));
      expect(map.elementAt(html.indexOf('hello')), doc.byId('p'));
      expect(map.elementAt(html.indexOf('<span') + 2), doc.byId('s'));
      expect(map.elementAt(html.indexOf('<div') + 1), doc.byId('a'));
      expect(map.elementAt(9999), DocumentArena.noNode);
    });

    test('reports where an element starts and ends', () {
      final doc = layoutHtml(html);
      final map = SourceMap(doc.arena, doc.parsed?.bufferId ?? 0);
      final b = doc.byId('b');
      expect(
        html.substring(map.startOf(b), map.endOf(b)),
        '<b id="b">bold</b>',
      );
    });

    test('script-made nodes have no source position', () {
      final doc = layoutHtml(html);
      final map = SourceMap(doc.arena, doc.parsed?.bufferId ?? 0);
      final fresh = doc.arena.createElement(Atoms.span);
      expect(map.startOf(fresh), -1);
    });
  });

  group('overlay', () {
    test('draws margin, padding and content tints', () async {
      final doc = layoutHtml(
        '<div id="a" style="margin:20px;padding:10px;width:100px;height:50px"></div>',
        width: 300,
        height: 200,
      );
      doc.pump(300, 200);
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 300, 200),
        Paint()..color = const Color(0xFFFFFFFF),
      );
      BoxModelOverlay().paint(
        canvas,
        doc,
        doc.byId('a'),
        const Rect.fromLTWH(0, 0, 300, 200),
      );
      final image = await recorder.endRecording().toImage(300, 200);
      final data = await image.toByteData();
      Color at(int x, int y) {
        final offset = (y * 300 + x) * 4;
        return Color.fromARGB(
          data!.getUint8(offset + 3),
          data.getUint8(offset),
          data.getUint8(offset + 1),
          data.getUint8(offset + 2),
        );
      }

      final margin = at(10, 60);
      expect(margin.red, greaterThan(margin.blue));
      final content = at(70, 60);
      expect(content.blue, greaterThan(content.red));
      final padding = at(25, 60);
      expect(padding.green, greaterThan(padding.red));
    });

    test('the absolute box includes ancestors and relative shifts', () {
      final doc = layoutHtml(
        '<div style="margin-left:30px;padding:10px"><div id="c" style="position:relative;left:5px;top:2px;height:10px"></div></div>',
      );
      final box = doc.layout.borderBoxInDocument(doc.byId('c'));
      expect(box.left, 45);
      expect(box.top, 12);
    });
  });

  group('inspect mode', () {
    Widget host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, height: 200, child: child),
      ),
    );

    testWidgets(
      'hovering highlights and clicking reports the node instead of clicking',
      (tester) async {
        final doc = layoutHtml(
          '<div id="a" style="height:100px"></div>',
          width: 300,
          height: 200,
        );
        final hovered = <int>[];
        final inspected = <int>[];
        var clicked = false;
        await tester.pumpWidget(
          host(
            HtmlView(
              document: doc,
              inspectMode: true,
              onHoverNode: hovered.add,
              onInspect: inspected.add,
            ),
          ),
        );
        doc.arena.addEventListener(doc.byId('a'), Atoms.click, 1);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(400, 400));
        await gesture.moveTo(const Offset(20, 20));
        await tester.pump();
        expect(hovered.last, doc.byId('a'));
        await tester.tapAt(const Offset(20, 20));
        expect(inspected.last, doc.byId('a'));
        expect(clicked, isFalse);
      },
    );

    testWidgets('Ctrl+click reports the node for a source jump', (
      tester,
    ) async {
      final doc = layoutHtml(
        '<div id="a" style="height:100px"></div>',
        width: 300,
        height: 200,
      );
      final inspected = <int>[];
      await tester.pumpWidget(
        host(HtmlView(document: doc, onInspect: inspected.add)),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(const Offset(20, 20));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(inspected.last, doc.byId('a'));
    });
  });
}
