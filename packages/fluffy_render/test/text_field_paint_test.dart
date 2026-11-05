import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _field =
    'display:block;margin:0;padding:0;border:0;width:100px;height:20px;'
    'font-size:10px;color:black;background:white';

void main() {
  test('a focused field draws its caret where the selection is', () async {
    final doc = layoutHtml('<input id="f" value="abcd" style="$_field">');
    final controller = InteractionController(doc);
    controller.pointerDown(21, 10, 0);
    controller.pointerUp(21, 10, 0);
    final pixels = await renderPixels(doc, width: 120, height: 30);
    final caretX = FieldGeometry.of(
      doc.layout,
    ).caretRect(doc.byId('f'), 2).left.round();
    expect(caretX, 20);
    expect(pixels.at(caretX, 10), 0xFF000000);
    // Ahem glyphs are solid, so past the text only the caret could be ink,
    // inside the focus ring a text field shows however it took focus.
    expect(pixels.inkIn(45, 2, 97, 18), 0);
  });

  test('a field script focuses draws its caret before its value, where '
      'its selection starts as script reads it', () async {
    final doc = layoutHtml('<input id="f" value="abcd" style="$_field">');
    final controller = InteractionController(doc);
    controller.focusNode(doc.byId('f'));
    final pixels = await renderPixels(doc, width: 120, height: 30);
    final caretX = FieldGeometry.of(
      doc.layout,
    ).caretRect(doc.byId('f'), 0).left.round();
    expect(caretX, 0);
    // The glyphs are solid: just past the text no caret is drawn.
    expect(pixels.inkIn(41, 2, 60, 18), 0);
    expect(controller.editor.selection.start, 0);
  });

  test('a selection is highlighted and hides the caret', () async {
    final doc = layoutHtml('<input id="f" value="ab  cd" style="$_field">');
    final controller = InteractionController(doc);
    controller.pointerDown(5, 10, 0);
    controller.editor.selectRange(2, 4);
    final pixels = await renderPixels(doc, width: 120, height: 30);
    expect(pixels.at(25, 10), ControlPainter.pageSelectionColor);
    expect(pixels.at(45, 10), 0xFF000000);
  });

  test(
    'the selection of a focused field is drawn as one on the page, its text '
    'white',
    () async {
      final doc = layoutHtml('<input id="f" value="abcd" style="$_field">');
      final controller = InteractionController(doc);
      controller.pointerDown(5, 10, 0);
      controller.editor.selectRange(0, 2);
      final pixels = await renderPixels(doc, width: 120, height: 30);
      // Ahem glyphs fill their box but for its bottom fifth.
      expect(pixels.at(5, 8), ControlPainter.selectedTextColor);
      expect(pixels.at(25, 8), 0xFF000000);
    },
  );

  test('an unfocused field shows the start of a long value, clipped', () async {
    final doc = layoutHtml(
      '<input id="f" value="${'x' * 20}" style="$_field">',
    );
    final pixels = await renderPixels(doc, width: 150, height: 30);
    expect(pixels.at(5, 10), 0xFF000000);
    expect(pixels.inkIn(101, 0, 150, 30), 0);
  });
}
