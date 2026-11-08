import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _font = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';

final _available = File(_font).existsSync();

FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'NotoCJK',
      serif: 'NotoCJK',
      monospace: 'NotoCJK',
      installed: const {'notocjk'},
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 16px sans-serif } div { width: 360px }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// The widths of the lines of the text in [id].
List<double> _widths(FluffyDocument doc, String id) {
  final node = doc.arena.firstChildIdx[doc.byId(id)];
  return [
    for (final rect in ClientRects(
      doc.layout,
    ).textRects(node, 0, doc.arena.textOf(node).length))
      (rect.width * 10).roundToDouble() / 10,
  ];
}

// Fullwidth CJK punctuation is trimmed as Chrome's text-spacing-trim trims
// it (line probe page scripts): of two marks side by side the blank half
// between them goes, at line starts only where the property asks.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_available) return;
    final loader = FontLoader('NotoCJK')
      ..addFont(
        Future.value(ByteData.sublistView(File(_font).readAsBytesSync())),
      );
    await loader.load();
  });

  test('two marks side by side lose the blank half between them', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a">（括弧）。終わり</div>'
      '<div id="b">「引用」（括弧）</div>'
      '<div id="c">漢字、「引用」</div>',
    );
    expect(_widths(doc, 'a'), [120]);
    expect(_widths(doc, 'b'), [120]);
    expect(_widths(doc, 'c'), [104]);
  });

  test('space-all trims nothing', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a" style="text-spacing-trim:space-all">（括弧）。終わり</div>',
    );
    expect(_widths(doc, 'a'), [128]);
  });

  test('trim-start trims an opening mark that starts a line', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a" style="text-spacing-trim:trim-start">「引用」です</div>'
      '<div id="b" style="text-spacing-trim:space-first">「引用」です</div>'
      '<div id="c" style="text-spacing-trim:space-first;width:96px">'
      '日本語の文章「引用」です</div>'
      '<div id="d" style="width:96px">日本語の文章「引用」です</div>',
    );
    expect(_widths(doc, 'a'), [88]);
    expect(_widths(doc, 'b'), [96]);
    expect(_widths(doc, 'c'), [96, 88]);
    expect(_widths(doc, 'd'), [96, 96]);
  });

  test('a line trimmed at its start keeps the ends of boxes before it', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a" style="width:40px;text-spacing-trim:trim-start">あ '
      '<b style="padding-right:10px">い </b>「う」</div>',
    );
    final node = doc.arena.lastChildIdx[doc.byId('a')];
    final rects = ClientRects(
      doc.layout,
    ).textRects(node, 0, doc.arena.textOf(node).length);
    expect(rects.first.left, closeTo(0, 0.5));
    expect(rects.first.top, closeTo(24, 0.5));
    expect(rects.first.width, closeTo(40, 0.5));
  });

  test('a mark beside a narrow bracket loses its blank half there', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a">(「</div><div id="b">(</div>'
      '<div id="c">」)</div><div id="d">)</div>',
    );
    expect(_widths(doc, 'a').single - _widths(doc, 'b').single, 8);
    expect(_widths(doc, 'c').single - _widths(doc, 'd').single, 8);
  });

  test('an opening mark a wrap parts from the mark before is whole', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<div id="a" style="width:112px">日本語の文章です引用とと、「次」</div>'
      '<div id="b" style="width:112px;text-spacing-trim:trim-start">'
      '日本語の文章です引用とと、「次」</div>',
    );
    expect(_widths(doc, 'a').last, 48);
    expect(_widths(doc, 'b').last, 40);
  });

  test('a closing bracket that would not fit at the end of a line loses '
      'its blank half there', () {
    // Chrome's text-spacing-trim allows the end of a line: a headline of
    // news.yahoo.co.jp kept 「…泣いた日」 on its last line in 202px.
    if (!_available) return markTestSkipped('the font is not installed');
    final doc = _layout(
      '<!DOCTYPE html>'
      '<div id="a" style="width:120px">あいうえおかき」です</div>'
      '<div id="b" style="width:120px">あいうえおかき）です</div>'
      '<div id="c" style="width:119px">あいうえおかき」です</div>'
      '<div id="d" style="width:120px">あいうえおかき。です</div>'
      '<div id="e" style="width:120px;text-spacing-trim:space-all">'
      'あいうえおかき」です</div>',
    );
    expect(_widths(doc, 'a'), [120, 32]);
    expect(_widths(doc, 'b'), [120, 32]);
    expect(_widths(doc, 'c'), [96, 64]);
    expect(_widths(doc, 'd'), [96, 63.2]);
    expect(_widths(doc, 'e'), [96, 64]);
  });
}
