import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _page =
    '<p id="a" style="margin:0;height:20px;font-size:10px">one two three</p>'
    '<p id="b" style="margin:0;height:20px;font-size:10px">four '
    '<b>five</b> <a href="/x?a=1&amp;b=2" class="c">six</a> &lt;7&gt;</p>';

final class _RichClipboard implements PageClipboard {
  final List<(String, String?)> writes = [];

  @override
  bool get acceptsHtml => true;

  @override
  Future<void> write(String text, {String? html}) async =>
      writes.add((text, html));
}

void main() {
  test('a selection across paragraphs copies each one cut at its ends', () {
    final controller = InteractionController(layoutHtml(_page));
    controller.pointerDown(41, 5, 0);
    controller.pointerMove(31, 25, 0);
    controller.pointerUp(31, 25, 0);
    expect(controller.selection.text, 'two three\nfou');
    expect(
      SelectionHtml.of(controller.selection),
      '<p style="font-size: 10px">two three</p>'
      '<p style="font-size: 10px">fou</p>',
    );
  });

  test('inline elements keep only the styles they change', () {
    final controller = InteractionController(layoutHtml(_page));
    controller.pointerDown(55, 25, 0, clickCount: 3);
    controller.pointerUp(55, 25, 0, clickCount: 3);
    expect(
      SelectionHtml.of(controller.selection),
      '<p style="font-size: 10px">four <b style="font-weight: 700">five</b> '
      '<a href="/x?a=1&amp;b=2" style="color: rgb(0, 0, 238); '
      'text-decoration: underline">six</a> &lt;7&gt;</p>',
    );
  });

  test('nothing selected copies no HTML', () {
    final controller = InteractionController(layoutHtml(_page));
    expect(SelectionHtml.of(controller.selection), '');
  });

  testWidgets(
    'copy gives a clipboard that takes HTML both the text and the fragment',
    (tester) async {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString('<p>one <i>two</i></p>');
      final clipboard = _RichClipboard();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 200,
            child: HtmlView(document: document, clipboard: clipboard),
          ),
        ),
      );
      await tester.tapAt(const Offset(150, 150));
      final command = switch (defaultTargetPlatform) {
        TargetPlatform.macOS => LogicalKeyboardKey.metaLeft,
        _ => LogicalKeyboardKey.controlLeft,
      };
      await tester.sendKeyDownEvent(command);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(command);
      expect(clipboard.writes, [
        (
          'one two',
          '<p style="font-size: 10px">one <i style="font-style: italic">two'
              '</i></p>',
        ),
      ]);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );
}
