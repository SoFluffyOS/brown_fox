import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// Where the text of a text field sits: its paragraph, how far it is
/// scrolled, where a caret or a selection goes and which offset a point
/// lands on. The painter draws fields through it and the interaction layer
/// places the caret with it, so both agree on every position.
///
/// A field's paragraph holds its shown text (dots for a password) and one
/// zero-width space after it, so the caret after the last character, even
/// after a final line break, has a glyph to stand on.
final class FieldGeometry {
  FieldGeometry._(this.engine);

  /// The geometry of the fields [engine] lays out.
  static FieldGeometry of(LayoutEngine engine) =>
      _byEngine[engine] ??= FieldGeometry._(engine);

  static final Expando<FieldGeometry> _byEngine = Expando('FieldGeometry');

  final LayoutEngine engine;

  static const int _keyBase = 0x60000000;
  static const String _sentinel = '​';

  /// Wide enough that a single-line field never wraps.
  static const double _unbounded = 1e6;

  final Map<int, (String, int, double)> _signatures = {};
  final Map<int, ui.Offset> _scroll = {};
  final Map<int, (int, int)> _composing = {};

  /// Whether the focused field's caret is drawn now: off between blinks
  /// and while the view does not have the keyboard.
  var caretShown = true;

  /// The part of the value an input method is still composing, which the
  /// field underlines, or `null`.
  (int, int)? composingOf(int node) => _composing[node];

  void setComposing(int node, (int, int)? range) {
    final changed = switch (range) {
      final (int, int) value => _composing[node] != value,
      null => _composing.containsKey(node),
    };
    if (!changed) return;
    switch (range) {
      case final (int, int) value:
        _composing[node] = value;
      case null:
        _composing.remove(node);
    }
    _arena.markDirty(node, DirtyFlags.paint);
  }

  DocumentArena get _arena => engine.arena;

  /// Whether [node] is a control whose value is typed: a textarea or a
  /// text-like input.
  bool isTextField(int node) => switch (_arena.tagAtom[node]) {
    Atoms.textarea => true,
    Atoms.input => isTextInputType(inputType(node)),
    _ => false,
  };

  /// The lowercased `type` of an input, `text` when absent.
  String inputType(int node) =>
      (_arena.attribute(node, Atoms.typeAttr) ?? 'text').toLowerCase();

  /// Whether an input of [type] takes typed text.
  static bool isTextInputType(String type) => switch (type) {
    'text' ||
    'search' ||
    'email' ||
    'url' ||
    'tel' ||
    'password' ||
    'number' => true,
    _ => false,
  };

  bool isMultiline(int node) => _arena.tagAtom[node] == Atoms.textarea;

  /// Whether the field hides what is typed.
  bool isObscured(int node) =>
      _arena.tagAtom[node] == Atoms.input && inputType(node) == 'password';

  /// The text the field shows for its value, one dot per code unit of a
  /// password so offsets stay the same.
  String shownText(int node) {
    final value = _arena.controls.value(node);
    return switch (isObscured(node)) {
      true => '•' * value.length,
      false => value,
    };
  }

  /// The content box of [node] relative to its border box, from the same
  /// metrics the painter uses. Every rectangle and point below is relative
  /// to the border box too.
  ui.Rect contentBox(int node) {
    final width = engine.width(node);
    final height = engine.height(node);
    final metrics = BoxMetrics(engine.style(node), width, engine.units);
    return ui.Rect.fromLTWH(
      metrics.contentLeft,
      metrics.contentTop,
      math.max(0, width - metrics.extraWidth),
      math.max(0, height - metrics.extraHeight),
    );
  }

  /// The field's paragraph, laid out for a content box [width] wide.
  ui.Paragraph paragraph(int node, double width) {
    final key = _keyBase + node;
    final text = shownText(node);
    final layoutWidth = switch (isMultiline(node)) {
      true => math.max(1.0, width),
      false => _unbounded,
    };
    final signature = (text, _arena.styleId[node], layoutWidth);
    final kept = engine.paragraphs[key];
    if (kept != null && _signatures[key] == signature) return kept;
    final style = engine.style(node);
    engine.text.prepareText(text, style);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textDirection: ui.TextDirection.ltr,
              fontSize: style.fontSize,
              maxLines: switch (isMultiline(node)) {
                true => null,
                false => 1,
              },
            ),
          )
          ..pushStyle(engine.text.textStyle(style, nativeShadows: true))
          ..addText('$text$_sentinel');
    final built = builder.build()
      ..layout(ui.ParagraphConstraints(width: layoutWidth));
    engine.paragraphs.put(key, built);
    _signatures[key] = signature;
    return built;
  }

  /// How far the field's text is scrolled inside its content box.
  ui.Offset scrollOf(int node) => _scroll[node] ?? ui.Offset.zero;

  /// Scrolls the field's text to [offset], as script sets its scroll
  /// position; the caller keeps it within how far the text reaches. Whether
  /// it moved.
  bool scrollTo(int node, ui.Offset offset) {
    if (offset == scrollOf(node)) return false;
    switch (offset == ui.Offset.zero) {
      case true:
        _scroll.remove(node);
      case false:
        _scroll[node] = offset;
    }
    _arena.markDirty(node, DirtyFlags.paint);
    return true;
  }

  /// Puts the text back at its start, as a field shows when it loses focus.
  void resetScroll(int node) => _scroll.remove(node);

  /// Where the text starts inside the content box, before scrolling: a
  /// single-line field centres its line vertically.
  double textTop(int node, ui.Paragraph paragraph, double height) =>
      switch (isMultiline(node)) {
        true => 0,
        false => (height - paragraph.height) / 2,
      };

  /// The caret before [offset], scroll applied.
  ui.Rect caretRect(int node, int offset) {
    final box = contentBox(node);
    final shown = paragraph(node, box.width);
    final origin = _textOrigin(node, shown, box);
    return _caretInParagraph(shown, offset).shift(origin);
  }

  ui.Rect _caretInParagraph(ui.Paragraph shown, int offset) {
    final glyph = shown.getGlyphInfoAt(math.max(0, offset));
    final line = shown.getLineMetricsAt(shown.getLineNumberAt(offset) ?? 0);
    final x = switch (glyph) {
      final info? => info.graphemeClusterLayoutBounds.left,
      null => 0.0,
    };
    final top = switch (line) {
      final metrics? => metrics.baseline - metrics.ascent,
      null => 0.0,
    };
    final height = switch (line) {
      final metrics? => metrics.ascent + metrics.descent,
      null => shown.height,
    };
    return ui.Rect.fromLTWH(x, top, 1, height);
  }

  /// Rectangles covering [start] to [end], scroll applied.
  List<ui.Rect> selectionRects(int node, int start, int end) {
    if (start == end) return const [];
    final box = contentBox(node);
    final shown = paragraph(node, box.width);
    final origin = _textOrigin(node, shown, box);
    return [
      for (final rect in shown.getBoxesForRange(start, end))
        rect.toRect().shift(origin),
    ];
  }

  /// The offset of the value the point ([x], [y]) lands on.
  int offsetAt(int node, double x, double y) {
    final box = contentBox(node);
    final shown = paragraph(node, box.width);
    final origin = _textOrigin(node, shown, box);
    final position = shown.getPositionForOffset(
      ui.Offset(x - origin.dx, y - origin.dy),
    );
    return position.offset.clamp(0, shownText(node).length);
  }

  /// The word around [offset], as the paragraph's line breaker sees it.
  (int, int) wordAt(int node, int offset) {
    final box = contentBox(node);
    final range = paragraph(
      node,
      box.width,
    ).getWordBoundary(ui.TextPosition(offset: offset));
    final length = shownText(node).length;
    return (range.start.clamp(0, length), range.end.clamp(0, length));
  }

  /// The start and end of the visual line holding [offset].
  (int, int) lineAt(int node, int offset) {
    final box = contentBox(node);
    final shown = paragraph(node, box.width);
    final range = shown.getLineBoundary(ui.TextPosition(offset: offset));
    final text = shownText(node);
    var end = range.end.clamp(0, text.length);
    // A hard break ends the line before it, not after.
    if (end > range.start && end <= text.length && text[end - 1] == '\n') {
      end--;
    }
    return (range.start.clamp(0, text.length), end);
  }

  /// The offset a line up or down from [offset] at the same x, or `null`
  /// when there is no such line.
  int? verticalMove(int node, int offset, {required bool down, double? x}) {
    final box = contentBox(node);
    final shown = paragraph(node, box.width);
    final line = shown.getLineNumberAt(offset) ?? 0;
    final target = switch (down) {
      true => line + 1,
      false => line - 1,
    };
    final metrics = shown.getLineMetricsAt(target);
    if (target < 0 || metrics == null) return null;
    final column = x ?? _caretInParagraph(shown, offset).left;
    final position = shown.getPositionForOffset(
      ui.Offset(column, metrics.baseline - metrics.ascent / 2),
    );
    return position.offset.clamp(0, shownText(node).length);
  }

  /// The x of the caret at [offset] in paragraph coordinates, which a run
  /// of up and down moves keeps.
  double caretColumn(int node, int offset) {
    final box = contentBox(node);
    return _caretInParagraph(paragraph(node, box.width), offset).left;
  }

  /// Scrolls the field so the caret at [offset] shows.
  void reveal(int node, int offset) {
    final box = contentBox(node);
    if (box.width <= 0) return;
    final shown = paragraph(node, box.width);
    final caret = _caretInParagraph(shown, offset);
    final current = scrollOf(node);
    var dx = current.dx;
    var dy = current.dy;
    switch (isMultiline(node)) {
      case true:
        if (caret.bottom - dy > box.height) dy = caret.bottom - box.height;
        if (caret.top - dy < 0) dy = caret.top;
        dy = dy.clamp(0.0, math.max(0.0, shown.height - box.height));
        dx = 0;
      case false:
        if (caret.right - dx > box.width) dx = caret.right - box.width;
        if (caret.left - dx < 0) dx = caret.left;
        final textWidth = shown.longestLine;
        dx = dx.clamp(0.0, math.max(0.0, textWidth + 1 - box.width));
        dy = 0;
    }
    final next = ui.Offset(dx, dy);
    if (next == current) return;
    switch (next == ui.Offset.zero) {
      case true:
        _scroll.remove(node);
      case false:
        _scroll[node] = next;
    }
    _arena.markDirty(node, DirtyFlags.paint);
  }

  ui.Offset _textOrigin(int node, ui.Paragraph shown, ui.Rect box) {
    final scroll = scrollOf(node);
    return ui.Offset(
      box.left - scroll.dx,
      box.top + textTop(node, shown, box.height) - scroll.dy,
    );
  }

  /// Forgets everything kept for [node], as when it leaves the document.
  void forget(int node) {
    _scroll.remove(node);
    _composing.remove(node);
    _signatures.remove(_keyBase + node);
  }
}
