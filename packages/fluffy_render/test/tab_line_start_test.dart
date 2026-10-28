import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tab reaches the next stop from the start of the line it stands on, not
/// of the line as it is unwrapped (checked with tool/line_probe.sh, page
/// tabs, row t32). Ahem glyphs are 10px at 10px, a stop 80px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ui.Rect lastRect(String whiteSpace, String text) {
    final doc = layoutHtml(
      '<div id="d" style="width:100px;font:10px/10px Ahem;'
      'white-space:$whiteSpace">$text</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    return ClientRects(doc.layout).textRects(node, 0, 100).last;
  }

  for (final whiteSpace in ['pre-wrap', 'break-spaces']) {
    test('$whiteSpace: a tab after a wrap is set from its own line', () {
      final rect = lastRect(whiteSpace, 'aaaa bbbbbbb\tcc');
      expect(rect.left, closeTo(80, 0.01));
      expect(rect.top, 10);
      expect(rect.width, closeTo(20, 0.01));
    });

    test('$whiteSpace: a wrap that moves a word before the tab', () {
      final rect = lastRect(whiteSpace, 'aaaaaaaa bb\tc');
      expect(rect.left, closeTo(80, 0.01));
      expect(rect.top, 10);
    });
  }

  test('a tab in break-spaces text wraps with the word before it', () {
    final doc = layoutHtml(
      '<div id="d" style="width:70px;font:10px/10px Ahem;tab-size:2;'
      'white-space:break-spaces">aa\tbb\tcc</div>',
    );
    final node = doc.arena.firstChildIdx[doc.byId('d')];
    final rect = ClientRects(doc.layout).textRects(node, 0, 100).last;
    expect(rect.left, closeTo(40, 0.01));
    expect(rect.top, 10);
  });
}
