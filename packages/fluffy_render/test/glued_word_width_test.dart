import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/long_word_lines.dart';
import 'package:flutter_test/flutter_test.dart';

/// A paragraph on one line whose boxes are given: a box glued to text that
/// reads from the right may have its word joiner set far from it, as the
/// text engine set arwiki's references.
final class _Laid implements ui.Paragraph {
  _Laid(this.boxes);

  final Map<int, ui.TextBox> boxes;

  @override
  List<ui.TextBox> getBoxesForRange(
    int start,
    int end, {
    ui.BoxHeightStyle boxHeightStyle = ui.BoxHeightStyle.tight,
    ui.BoxWidthStyle boxWidthStyle = ui.BoxWidthStyle.tight,
  }) => [
    for (var at = start; at < end; at++) ?boxes[at],
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a glued word is as wide as its pieces, wherever they stand', () {
    // a, a box glued after it by a word joiner, then a space and b.
    const text = 'a￼⁠ b';
    final laid = _Laid({
      0: const ui.TextBox.fromLTRBD(500, 0, 510, 10, ui.TextDirection.rtl),
      1: const ui.TextBox.fromLTRBD(480, 0, 500, 10, ui.TextDirection.ltr),
      2: const ui.TextBox.fromLTRBD(4000, 0, 4000, 10, ui.TextDirection.rtl),
      3: const ui.TextBox.fromLTRBD(470, 0, 480, 10, ui.TextDirection.rtl),
      4: const ui.TextBox.fromLTRBD(460, 0, 470, 10, ui.TextDirection.rtl),
    });
    expect(LongWordLines.widestGluedIn(text, laid), 30);
  });
}
