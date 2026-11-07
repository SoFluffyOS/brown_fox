import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/src/layout/middle_dots.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _font = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';

final _available = File(_font).existsSync();

/// The width of the text in each element of [ids] in [html], laid out in
/// Noto Sans CJK at 20px.
List<double> _widths(String html, List<String> ids) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'NotoCJK',
      serif: 'NotoCJK',
      monospace: 'NotoCJK',
      installed: const {'notocjk'},
    ),
  );
  document.extraSheets.add('body { margin: 0; font: 20px sans-serif }');
  document.loadString(html);
  document.pump(800, 600);
  return [
    for (final id in ids)
      () {
        final node = document.arena.firstChildIdx[document.byId(id)];
        final rects = ClientRects(
          document.layout,
        ).textRects(node, 0, document.arena.textOf(node).length);
        return (rects.first.width * 100).roundToDouble() / 100;
      }(),
  ];
}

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

  test('a dot between Hangul in Korean text is drawn at its common width, '
      'beside Latin in its narrow Korean form, as Chrome draws them', () {
    if (!_available) return markTestSkipped('the font is not installed');
    final widths = _widths(
      '<p lang="ko"><span id="a">가·가</span> <span id="b">가가</span> '
      '<span id="c">a·a</span> <span id="d">aa</span></p>',
      ['a', 'b', 'c', 'd'],
    );
    expect(widths[0] - widths[1], closeTo(11.22, 0.05));
    expect(widths[2] - widths[3], closeTo(5.58, 0.05));
  });

  group('middle dots Chrome shapes in a run of their own', () {
    test('between Hangul, or beside Hangul with nothing after it', () {
      expect(MiddleDots.ownRuns('한국·미국'), {2});
      expect(MiddleDots.ownRuns('가·'), {1});
      expect(MiddleDots.ownRuns('·가'), {0});
      expect(MiddleDots.ownRuns('가·1'), {1, 2});
    });

    test('with the spaces of its run', () {
      expect(MiddleDots.ownRuns('가 · 가'), {2, 3});
    });

    test('not beside Latin or Han, whose runs it joins', () {
      expect(MiddleDots.ownRuns('a·a'), isEmpty);
      expect(MiddleDots.ownRuns('가·a'), isEmpty);
      expect(MiddleDots.ownRuns('a·가'), isEmpty);
      expect(MiddleDots.ownRuns('韓·美'), isEmpty);
    });

    test('not in text with no other script, shaped in the language', () {
      expect(MiddleDots.ownRuns('·'), isEmpty);
      expect(MiddleDots.ownRuns('· ·'), isEmpty);
    });
  });
}
