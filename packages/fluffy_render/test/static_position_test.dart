import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _font = '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';

final _available = File(_font).existsSync();

FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'LiberationSans',
      serif: 'LiberationSans',
      monospace: 'LiberationSans',
      installed: const {'liberationsans'},
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 16px sans-serif } div { width: 200px } '
    '.a { position: absolute }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

ui.Rect _box(FluffyDocument doc, String id) =>
    ClientRects(doc.layout).of(doc.byId(id)).first;

// An absolutely positioned box with no insets stands where it would have
// stood in flow, as Chrome has it (line probe pages abspos and spaces): an
// inline-level one on its line after the text before it, a block-level one
// below that line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_available) return;
    final loader = FontLoader('LiberationSans')
      ..addFont(
        Future.value(ByteData.sublistView(File(_font).readAsBytesSync())),
      );
    await loader.load();
  });

  test('an inline box stands after the text before it', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div><p id="t" style="margin:0">one two</p></div>'
      '<div>one two<span id="a" class="a">x</span></div>'
      '<div>one <span id="b" class="a">x</span>two three</div>'
      '<div>one <i>two <span id="c" class="a">x</span>three</i></div>',
    );
    final text = ClientRects(doc.layout).of(doc.byId('t')).first;
    expect(_box(doc, 'a').left, closeTo(56.05, 0.5));
    expect(_box(doc, 'a').top, closeTo(text.bottom, 0.5));
    expect(_box(doc, 'b').left, closeTo(31.14, 0.5));
    expect(_box(doc, 'c').left, closeTo(60.5, 0.5));
  });

  test('a box after a break starts the next line', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d">one two<br><span id="a" class="a">x</span>three</div>'
      '<div id="e">one two<br><span id="b" class="a">x</span></div>',
    );
    final d = _box(doc, 'd');
    final e = _box(doc, 'e');
    expect(_box(doc, 'a').left, 0);
    expect(_box(doc, 'a').top, closeTo(d.top + d.height / 2, 0.5));
    expect(_box(doc, 'b').left, 0);
    expect(_box(doc, 'b').top, closeTo(e.bottom, 0.5));
  });

  test('a box met where a line wraps ends that line', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d">one two three four five six '
      '<span id="a" class="a">x</span>seven eight</div>',
    );
    expect(_box(doc, 'a').left, closeTo(182.3, 0.5));
    expect(_box(doc, 'a').top, closeTo(_box(doc, 'd').top, 0.5));
  });

  test('a box in centred or right-aligned text stands after its text', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div style="text-align:center">one two<span id="a" class="a">x</span>'
      '</div>'
      '<div style="text-align:right">one two<span id="b" class="a">x</span>'
      '</div>'
      '<div style="text-align:center"><span id="c" class="a">x</span>'
      'one two</div>',
    );
    expect(_box(doc, 'a').left, closeTo(128.02, 0.5));
    expect(_box(doc, 'b').left, closeTo(200, 0.5));
    expect(_box(doc, 'c').left, closeTo(71.97, 0.5));
  });

  test('in a line read from the right a box ends where the text ends', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div dir="rtl">abc def<span id="a" class="a">x</span></div>',
    );
    expect(_box(doc, 'a').right, closeTo(147.52, 0.5));
  });

  test('between text read from the left in such a line it starts there', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div dir="rtl">one two <span id="a" class="a">x</span>three four</div>',
    );
    final after = doc.arena.nextSiblingIdx[doc.byId('a')];
    final text = ClientRects(doc.layout).textRects(after, 0, 5).first;
    expect(_box(doc, 'a').left, closeTo(text.left, 0.01));
    expect(text.right, lessThan(200));
  });

  test('a block-level box stands below the line it is met on', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="d">one two<div id="a" class="a">x</div> three</div>',
    );
    final d = _box(doc, 'd');
    expect(_box(doc, 'a').left, 0);
    expect(_box(doc, 'a').top, closeTo(d.bottom, 0.5));
  });
}
