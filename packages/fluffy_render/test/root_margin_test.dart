import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The root element stands at its margins, as Chrome puts it: WordPress's
/// `html { margin-top: 32px }` for its admin bar moves the whole page down,
/// while boxes placed against the initial containing block stay where they
/// are (probes t1126, t1140..t1142).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void expectRect(Rect rect, Rect want) {
    expect(
      [rect.left, rect.top, rect.right, rect.bottom],
      [
        closeTo(want.left, 0.01),
        closeTo(want.top, 0.01),
        closeTo(want.right, 0.01),
        closeTo(want.bottom, 0.01),
      ],
    );
  }

  test('a top margin on the root moves the page down', () {
    final doc = layoutHtml(
      '<!doctype html><style>html{margin-top:32px}body{margin:8px}</style>'
      '<div id="s" style="position:absolute;left:80px;width:10px;'
      'height:10px"></div>'
      '<div id="a" style="height:20px"></div>'
      '<div id="t" style="position:absolute;top:0;left:50px;width:10px;'
      'height:10px"></div>'
      '<div id="f" style="position:fixed;top:0;left:0;width:10px;'
      'height:10px"></div>',
      resetBody: false,
    );
    final layout = doc.layout;
    expectRect(
      layout.borderBoxInDocument(doc.byId('a')),
      const Rect.fromLTRB(8, 40, 392, 60),
    );
    expect(layout.borderBoxInDocument(layout.rootElement()).top, 32);
    // Against the initial containing block: where the insets put it.
    expectRect(
      layout.borderBoxInDocument(doc.byId('t')),
      const Rect.fromLTRB(50, 0, 60, 10),
    );
    expectRect(
      layout.borderBoxInDocument(doc.byId('f')),
      const Rect.fromLTRB(0, 0, 10, 10),
    );
    // At its static position, which moved with the page.
    expectRect(
      layout.borderBoxInDocument(doc.byId('s')),
      const Rect.fromLTRB(80, 40, 90, 50),
    );
    expect(layout.documentHeight, 32 + 8 + 20 + 8);
  });

  test('offsets under body count from the root, as Chrome counts them', () {
    final doc = layoutHtml(
      '<!doctype html><style>html{margin:32px 0 0 10px}body{margin:8px}'
      '</style><div id="s" style="position:absolute;left:80px;width:10px;'
      'height:10px"></div><div id="a" style="height:20px"></div>',
      resetBody: false,
    );
    final rects = ClientRects(doc.layout);
    // A box in the flow: from the root's border box.
    expect(rects.offsetBox(doc.byId('a'))?.topLeft, const Offset(8, 8));
    // An absolute one: from the document, as its containing block is.
    expect(rects.offsetBox(doc.byId('s'))?.topLeft, const Offset(80, 40));
    // `body` itself: 0, 0.
    final body = rects.offsetBox(doc.layout.arena.flatParent(doc.byId('a')));
    expect(body?.topLeft, Offset.zero);
    expect(body?.width, 400 - 10 - 16);
    // The root: where it stands.
    expect(
      rects.offsetBox(doc.layout.rootElement())?.topLeft,
      const Offset(10, 32),
    );
  });

  test('margins on every side, and auto ones, place the root', () {
    final doc = layoutHtml(
      '<!doctype html><style>html{margin:10px 20px 30px 40px;'
      'border:3px solid;padding:5px}body{margin:0}</style>'
      '<div id="a" style="height:20px"></div>',
      resetBody: false,
    );
    final layout = doc.layout;
    expectRect(
      layout.borderBoxInDocument(doc.byId('a')),
      const Rect.fromLTRB(48, 18, 372, 38),
    );
    expect(layout.documentWidth, 400);
    final centred = layoutHtml(
      '<!doctype html><style>html{width:200px;margin:0 auto}'
      'body{margin:0}</style><div id="a" style="height:20px"></div>',
      resetBody: false,
    );
    expectRect(
      centred.layout.borderBoxInDocument(centred.byId('a')),
      const Rect.fromLTRB(100, 0, 300, 20),
    );
  });
}
