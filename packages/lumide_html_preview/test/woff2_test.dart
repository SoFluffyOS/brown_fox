import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/src/fonts/woff2.dart';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

int u32(Uint8List data, int at) =>
    (data[at] << 24) |
    (data[at + 1] << 16) |
    (data[at + 2] << 8) |
    data[at + 3];

int u16(Uint8List data, int at) => (data[at] << 8) | data[at + 1];

/// Table tag to its offset and length in an sfnt file.
Map<String, (int, int)> tables(Uint8List sfnt) {
  final count = u16(sfnt, 4);
  return {
    for (var index = 0; index < count; index++)
      String.fromCharCodes(sfnt.sublist(12 + 16 * index, 16 + 16 * index)): (
        u32(sfnt, 12 + 16 * index + 8),
        u32(sfnt, 12 + 16 * index + 12),
      ),
  };
}

double width(String family, String text) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle())
    ..pushStyle(ui.TextStyle(fontFamily: family, fontSize: 20))
    ..addText(text);
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: 1000));
  return paragraph.maxIntrinsicWidth;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only WOFF2 data is recognised', () {
    expect(isWoff2(fixture('inter-cyrillic.woff2')), isTrue);
    expect(isWoff2(Uint8List.fromList([1, 2, 3, 4, 5])), isFalse);
    expect(woff2ToSfnt(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
    expect(woff2ToSfnt(Uint8List(0)), isNull);
  });

  test('a WOFF2 font becomes a valid TrueType file', () {
    final sfnt = woff2ToSfnt(fixture('inter-cyrillic.woff2'))!;
    expect(u32(sfnt, 0), 0x00010000);
    final found = tables(sfnt);
    expect(found.keys, containsAll(['glyf', 'loca', 'hmtx', 'head', 'maxp']));

    // The checksum of the whole file is the magic number once
    // head.checkSumAdjustment is in place.
    var sum = 0;
    for (var at = 0; at + 4 <= sfnt.length; at += 4) {
      sum = (sum + u32(sfnt, at)) & 0xFFFFFFFF;
    }
    expect(sum, 0xB1B0AFBA);

    // loca ends where glyf ends and never goes backwards.
    final (locaAt, locaLength) = found['loca']!;
    final (_, glyfLength) = found['glyf']!;
    final glyphs = u16(sfnt, found['maxp']!.$1 + 4);
    expect(locaLength, (glyphs + 1) * 4);
    var previous = 0;
    for (var index = 0; index <= glyphs; index++) {
      final offset = u32(sfnt, locaAt + index * 4);
      expect(offset, greaterThanOrEqualTo(previous));
      previous = offset;
    }
    expect(previous, glyfLength);

    // The rebuilt hmtx has one entry per glyph.
    final metrics = u16(sfnt, found['hhea']!.$1 + 34);
    expect(found['hmtx']!.$2, metrics * 4 + (glyphs - metrics) * 2);
  });

  test('the engine draws the converted font and not a fallback', () async {
    final sfnt = woff2ToSfnt(fixture('inter-cyrillic.woff2'))!;
    await ui.loadFontFromList(sfnt, fontFamily: 'ConvertedInter');
    // The test environment draws every unknown family as boxes of equal
    // width, so different widths show real outlines and metrics.
    expect(
      width('ConvertedInter', 'жжж'),
      isNot(equals(width('ConvertedInter', 'ііі'))),
    );
  });

  test('a monospaced font keeps one advance for every glyph', () async {
    final sfnt = woff2ToSfnt(fixture('jetbrains-mono-cyrillic.woff2'))!;
    await ui.loadFontFromList(sfnt, fontFamily: 'ConvertedMono');
    expect(width('ConvertedMono', 'жжж'), width('ConvertedMono', 'ііі'));
    expect(width('ConvertedMono', 'жжж'), isNot(equals(width('Nope', 'жжж'))));
  });
}
