import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// The `alt` text a browser shows for a picture that did not load: the
/// broken-image icon at the top left and the text after it, wrapping like
/// any text. In a line the pair is a shrink-to-fit inline block, whatever
/// size the picture was given; a block-level or positioned picture keeps
/// its box and shows them inside it.
abstract final class BrokenAlt {
  /// Side of the icon before the text.
  static const double iconSize = 16;

  static final RegExp _asciiSpaces = RegExp('[ \t\n\r\f]+');
  static final RegExp _edgeSpaces = RegExp(r'^ | $');
  // Keyed by the fonts' version too: a web font that arrives after the
  // text was measured in the fallback changes its widths.
  static final Map<(String, int, int), (double, double)> _widths = {};
  static final Map<(String, int, double, int), (double, double)> _lines = {};

  /// Whether the picture [node] is given both a width and a height, by
  /// attributes or by [style].
  static bool isSized(LayoutEngine engine, int node, ComputedStyle style) {
    final arena = engine.arena;
    return (style.kindOf(Prop.width) == ValueKind.length ||
            givesSize(arena, node, Atoms.width)) &&
        (style.kindOf(Prop.height) == ValueKind.length ||
            givesSize(arena, node, Atoms.height));
  }

  /// Whether the `width` or `height` [attribute] of [node] is a size: an
  /// empty or wordy one is not, as if it were not there.
  static bool givesSize(DocumentArena arena, int node, int attribute) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return false;
    return _size.hasMatch(raw);
  }

  static final RegExp _size = RegExp(r'^[ \t\n\r\f]*\d');

  /// The text of the `alt` of [node]: only ASCII white space collapses, so
  /// a no-break space stays.
  static String textOf(LayoutEngine engine, int node) {
    final arena = engine.arena;
    return (arena.attribute(node, arena.atoms.intern('alt')) ?? '')
        .replaceAll(_asciiSpaces, ' ')
        .replaceAll(_edgeSpaces, '');
  }

  /// The style the text takes in a line: the picture's own, as Chrome
  /// draws the fallback inside the picture, so its font, line height and
  /// color are those it sets. Where those are the inline box's around it,
  /// the text takes that box's style, which carries the underline of the
  /// link it sits in.
  static ComputedStyle shownStyle(LayoutEngine engine, int node) =>
      engine.style(_shownNode(engine, node));

  /// The style id of [shownStyle], which keys what is measured in it.
  static int shownStyleId(LayoutEngine engine, int node) =>
      engine.arena.styleId[_shownNode(engine, node)];

  /// [node], or the inline box around it whose style its text takes.
  static int _shownNode(LayoutEngine engine, int node) {
    final own = engine.style(node);
    final parent = engine.arena.flatParent(node);
    if (parent == DocumentArena.noNode) return node;
    final around = engine.style(parent);
    // A block around it, such as a table cell aligned to its middle, has
    // nothing of an inline box to give.
    final sameText =
        around.display == Kw.inline &&
        own.fontSize == around.fontSize &&
        own.color == around.color &&
        own.fontWeight == around.fontWeight &&
        own.isItalic == around.isItalic &&
        own.rawAtom(Prop.fontFamily) == around.rawAtom(Prop.fontFamily) &&
        own.kindOf(Prop.lineHeight) == around.kindOf(Prop.lineHeight) &&
        own.numberOf(Prop.lineHeight) == around.numberOf(Prop.lineHeight) &&
        own.pxOf(Prop.lineHeight) == around.pxOf(Prop.lineHeight);
    return switch (sameText) {
      true => parent,
      false => node,
    };
  }

  /// The room of the icon and [text] after it in [style], on lines as a
  /// block of that text makes them, not laid out yet.
  static ui.Paragraph paragraph(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
  ) {
    final script = ParagraphScript(
      engine.text,
      style,
      ellipsis: false,
      strut: true,
      quirks: engine.styles.quirksMode,
    )..addSpacer(iconSize);
    script.addText(text);
    return script.build();
  }

  /// The narrowest and the widest the icon and [text] stand in [style]: the
  /// longest word or the icon, and the whole text on one line. Measured once
  /// per text, style and set of fonts.
  static (double, double) widthsOf(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
    int styleId,
  ) {
    final key = (text, styleId, engine.text.fonts.version);
    if (_widths[key] case final known?) return known;
    final built = paragraph(engine, text, style)
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final widths = (
      LayoutUnit.ceil(math.max(iconSize, built.minIntrinsicWidth)),
      LayoutUnit.ceil(built.maxIntrinsicWidth),
    );
    built.dispose();
    if (_widths.length > 256) _widths.clear();
    return _widths[key] = widths;
  }

  /// How tall the icon and [text] stand at [width], at least the icon, and
  /// where the first line's baseline is from their top.
  static (double, double) linesAt(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
    int styleId,
    double width,
  ) {
    // Nothing but the icon: a line of text adds no height to it, and it
    // stands on the baseline as an empty inline block does.
    if (text.isEmpty) return (iconSize, iconSize);
    final key = (text, styleId, width, engine.text.fonts.version);
    if (_lines[key] case final known?) return known;
    final built = paragraph(engine, text, style)
      ..layout(ui.ParagraphConstraints(width: width));
    // The first line is as tall as the text's content area, as Chrome
    // sizes a line of the fallback, and each further line adds the line
    // height; the text stands on the first line's ascent.
    var count = math.max(1, built.computeLineMetrics().length);
    var step = built.height / count;
    // A word wider than the box overflows it in Chrome, where the text
    // engine breaks it: the lines are counted with words kept whole.
    final area = firstLine(engine, style);
    // A line of nothing but the icon is as tall as the icon.
    var firstHeight = area.ascent + area.descent;
    if (built.minIntrinsicWidth > width) {
      final (lines, iconAlone) = _wholeWordLines(built, text, width);
      count = lines;
      if (iconAlone) firstHeight = iconSize;
      step = switch (style.kindOf(Prop.lineHeight) == ValueKind.normal) {
        true => area.ascent + area.descent,
        false => style.lineHeightPx,
      };
    }
    final lines = (
      math.max(iconSize, firstHeight + (count - 1) * step),
      area.ascent,
    );
    built.dispose();
    if (_lines.length > 256) _lines.clear();
    return _lines[key] = lines;
  }

  /// How many lines the icon and [text], laid out in [built], fill at
  /// [width] when no word is broken: the text breaks after spaces and
  /// hyphens, and a piece wider than the line stands on a line of its own.
  static (int, bool) _wholeWordLines(
    ui.Paragraph built,
    String text,
    double width,
  ) {
    built.layout(const ui.ParagraphConstraints(width: double.infinity));
    // The icon stands before the text, one character of the paragraph.
    var lines = 1;
    var used = iconSize;
    var start = 0;
    var iconAlone = false;
    for (final match in _breakAfter.allMatches(text)) {
      final end = match.end;
      if (end <= start) continue;
      final piece = text.substring(start, end);
      final boxes = built.getBoxesForRange(1 + start, 1 + end);
      final trimmed = piece.trimRight();
      final widthOf = switch (boxes.isEmpty) {
        true => 0.0,
        false => boxes.last.right - boxes.first.left,
      };
      final trailing = switch (trimmed.length == piece.length) {
        true => 0.0,
        false => _spaceWidth(built, 1 + start + trimmed.length, 1 + end),
      };
      if (used > 0 && used + widthOf - trailing > width) {
        if (lines == 1 && start == 0) iconAlone = true;
        lines++;
        used = 0;
      }
      used += widthOf;
      start = end;
    }
    return (lines, iconAlone);
  }

  static double _spaceWidth(ui.Paragraph built, int from, int to) {
    final boxes = built.getBoxesForRange(from, to);
    if (boxes.isEmpty) return 0;
    return boxes.last.right - boxes.first.left;
  }

  static final RegExp _breakAfter = RegExp(r'[^ \-]*(?:-+|\s+|$)');

  /// How tall the icon and the `alt` text of the picture [node] are in a
  /// block [width] wide: nothing for an empty `alt` attribute, the icon for
  /// none, else the lines the text wraps into beside the icon.
  static double heightAt(
    LayoutEngine engine,
    int node,
    ComputedStyle style,
    double width,
  ) {
    final alt = textOf(engine, node);
    if (alt.isNotEmpty) {
      final (height, _) = linesAt(
        engine,
        alt,
        style,
        engine.arena.styleId[node],
        width,
      );
      return height;
    }
    final present = engine.arena.hasAttribute(
      node,
      engine.arena.atoms.intern('alt'),
    );
    return switch (present) {
      true => 0,
      false => iconSize,
    };
  }

  /// The content area of a line of the text in [style].
  static ({double ascent, double descent}) firstLine(
    LayoutEngine engine,
    ComputedStyle style,
  ) {
    final box = engine.text.freshBoxes.box(style);
    return (ascent: box.ascent, descent: box.descent);
  }

  /// The width of the inline block of the icon and [text] in a line [room]
  /// wide: shrink-to-fit, between the longest word and the whole text.
  static double fitWidth(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
    int styleId,
    double room,
  ) {
    final (narrowest, widest) = widthsOf(engine, text, style, styleId);
    return math.min(widest, math.max(narrowest, room));
  }
}
