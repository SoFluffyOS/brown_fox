import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The edge of an inline box written as a no-break space is as wide as the
/// edge in a font whose no-break space advances otherwise than its space
/// (Noto Sans Hebrew: 260 against 270 units; csstricks' title font sets the
/// margins of its tags 14% too wide when the room is sized by the space).
const _font = '/usr/share/fonts/truetype/noto/NotoSansHebrew-Regular.ttf';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final available = File(_font).existsSync();

  setUpAll(() async {
    if (!available) return;
    final loader = FontLoader('NotoHebrew')
      ..addFont(
        Future.value(ByteData.sublistView(File(_font).readAsBytesSync())),
      );
    await loader.load();
  });

  test('an end margin before a space is as wide as the margin', () {
    if (!available) return markTestSkipped('the font is not installed');
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'NotoHebrew',
        serif: 'NotoHebrew',
        monospace: 'NotoHebrew',
      ),
    );
    document.loadString(
      '<body style="margin:0;font:100px sans-serif">'
      '<span id="a" style="margin-right:50px">a</span><span id="b">b</span> '
      '<span id="c" style="margin-left:50px">c</span>',
    );
    document.pump(2000, 600);
    final rects = ClientRects(document.layout);
    final a = rects.of(document.byId('a')).single;
    final b = rects.of(document.byId('b')).single;
    expect(b.left, closeTo(a.right + 50, 0.05));
    final c = rects.of(document.byId('c')).single;
    final space = c.left - 50 - b.right;
    expect(space, closeTo(27, 0.05));
  });
}
