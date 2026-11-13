import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A bitmap `list-style-image` sizes its marker as Chrome lays it out once
// it has loaded: inside, the text starts 7px after the picture; outside, a
// picture taller than the text makes the first line taller. Its size is
// the original's, which a host that keeps a smaller copy answers through
// `naturalSizeForUrl`, and layout says it used the address, so the
// picture's arrival lays the page out again and does not only paint it.
// Layout asked for the decoded copy alone and never said it used it.
final class _Bitmaps extends ReplacedSizes {
  _Bitmaps();

  final List<String> layoutUrls = [];

  @override
  void layoutUsesUrl(String url) => layoutUrls.add(url);

  @override
  ui.Size? naturalSizeForUrl(String url) => switch (url) {
    'wide.png' => const ui.Size(40, 20),
    'tall.png' => const ui.Size(30, 60),
    _ => null,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument load(_Bitmaps sizes, String list) {
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: sizes,
    );
    doc.extraSheets.add('body { margin: 0 }');
    doc.loadString(
      '<!DOCTYPE html><ul style="margin:0;padding-left:40px;'
      'font:16px/20px Ahem;$list"><li id="i"><span id="t" style="display:inline-block">x</span></li>'
      '</ul>',
    );
    doc.pump(300, 200);
    return doc;
  }

  test('an inside picture moves the text past it', () {
    final doc = load(_Bitmaps(), 'list-style:url(wide.png) inside');
    expect(doc.boxOf('t').x, 87);
  });

  test('an outside picture taller than the text makes the line taller', () {
    final doc = load(_Bitmaps(), 'list-style-image:url(tall.png)');
    expect(doc.boxOf('i').height, greaterThan(60));
  });

  test('layout says it used the address', () {
    final sizes = _Bitmaps();
    load(sizes, 'list-style-image:url(wide.png)');
    expect(sizes.layoutUrls, contains('wide.png'));
  });
}
