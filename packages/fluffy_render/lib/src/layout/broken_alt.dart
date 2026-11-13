import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// One line of `alt` text: what it shows and where it stands from the top
/// left of the box's content.
typedef AltLine = ({String text, double left, double top});

/// The lines of `alt` text at one width, how tall each is, how tall they
/// stand with the icon and where the last line's baseline is.
typedef AltLines = ({
  List<AltLine> lines,
  double lineHeight,
  double height,
  double baseline,
});

/// The `alt` text a browser shows for a picture that did not load: the
/// broken-image icon at the top left and the text after it, wrapping like
/// any text. In a line the pair is a shrink-to-fit inline block, whatever
/// size the picture was given; a block-level or positioned picture keeps
/// its box and shows them inside it.
abstract final class BrokenAlt {
  /// Side of the icon before the text.
  static const double iconSize = 16;

  /// How tall the box of the icon is: the icon in the 1px border and 1px
  /// padding Chrome holds it in.
  static const double iconBox = iconSize + 4;

  /// The width under which Chrome hides the icon: the icon and the border
  /// and padding before it.
  static const double iconWithOffset = iconSize + 2;

  static final RegExp _asciiSpaces = RegExp('[ \t\n\r\f]+');
  static final RegExp _edgeSpaces = RegExp(r'^ | $');
  // Keyed by the fonts' version too: a web font that arrives after the
  // text was measured in the fallback changes its widths.
  // Keyed by the style's values, which pages and documents share, not by
  // its id, which is only one document's.
  static final Map<(String, ComputedStyle, int), (double, double)> _widths = {};
  // Keyed by the device scale too: lines stand a line height apart in the
  // pixels of the screen, and documents on screens of different pixel
  // ratios share this.
  static final Map<(String, ComputedStyle, double, int, double), AltLines>
  _lines = {};

  /// Whether the picture [node] is given both a width and a height, by
  /// attributes or by [style]: an attribute counts even where the style sets
  /// its size to auto, as Chrome keeps the box of a broken picture whose
  /// attributes give both, its ratio then giving the size set aside.
  static bool isSized(LayoutEngine engine, int node, ComputedStyle style) {
    final arena = engine.arena;
    final sized = engine.sizedBy(node);
    // An absolutely positioned picture held between both insets of an axis
    // has its size there, as Chrome gives a broken one.
    bool between(int start, int end) =>
        style.isOutOfFlow && !style.isAuto(start) && !style.isAuto(end);
    final wide =
        style.kindOf(Prop.width) == ValueKind.length ||
        givesSize(arena, sized, Atoms.width) ||
        between(Prop.left, Prop.right);
    final tall =
        style.kindOf(Prop.height) == ValueKind.length ||
        givesSize(arena, sized, Atoms.height) ||
        between(Prop.top, Prop.bottom);
    if (wide && tall) return true;
    // In a line, an aspect-ratio gives the size of the other axis from one
    // (out of a line the picture's fallback block takes it as any block).
    final inLine =
        style.display == Kw.inline || style.display == Kw.inlineBlock;
    return inLine && (wide || tall) && engine.block.aspectRatio(style) != null;
  }

  /// Whether [style], a picture's, sets the size the `width` or `height`
  /// [attribute] gives to `auto`, which sets the attribute aside in Chrome
  /// as any declaration overrides a presentational hint.
  static bool setsAside(ComputedStyle style, int attribute) {
    final bit = switch (attribute == Atoms.width) {
      true => 1,
      false => 2,
    };
    return style.numberOf(Prop.autoSizes).toInt() & bit != 0;
  }

  /// Whether the `width` or `height` [attribute] of [node] is a size: an
  /// empty or wordy one is not, as if it were not there, and neither is one
  /// the picture's [style] sets aside.
  static bool givesSize(
    DocumentArena arena,
    int node,
    int attribute, {
    ComputedStyle? style,
  }) {
    if (style != null && setsAside(style, attribute)) return false;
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

  /// One line of the text, [line], in [style], not laid out yet.
  static ui.Paragraph lineParagraph(
    LayoutEngine engine,
    String line,
    ComputedStyle style,
  ) {
    final script = ParagraphScript(
      engine.text,
      style,
      ellipsis: false,
      strut: true,
      quirks: engine.styles.quirksMode,
    )..addText(line);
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
    final key = (text, style, engine.text.fonts.version);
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
  /// where the last line's baseline is from their top.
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
    final lines = shownLines(engine, text, style, width);
    return (lines.height, lines.baseline);
  }

  /// The lines the icon and [text] are set in at [width], as layout sizes
  /// them and the painter draws them.
  ///
  /// Chrome floats the icon at the top left and sets the text in lines of
  /// its line height around it: a line beside the icon has the room it
  /// leaves, a line whose first word does not fit there moves down below
  /// it, and words are kept whole, breaking after spaces and hyphens, a
  /// word wider than the box overflowing it on a line of its own.
  static AltLines shownLines(
    LayoutEngine engine,
    String text,
    ComputedStyle style,
    double width,
  ) {
    final key = (
      text,
      style,
      width,
      engine.text.fonts.version,
      engine.deviceScale,
    );
    if (_lines[key] case final known?) return known;
    final built = paragraph(engine, text, style)
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // On one line as wide as it is: a line of no end would put the text of
    // a centred block nowhere, where nothing can be measured.
    built.layout(
      ui.ParagraphConstraints(
        width: built.maxIntrinsicWidth.ceilToDouble() + 1,
      ),
    );
    final area = firstLine(engine, style);
    final content = area.ascent + area.descent;
    final lineHeight = switch (style.kindOf(Prop.lineHeight)) {
      ValueKind.normal => content,
      _ => style.lineHeightPx,
    };
    double room(double top) => switch (top < iconSize) {
      true => width - iconSize,
      false => width,
    };
    final lines = <AltLine>[];
    var top = 0.0;
    var used = 0.0;
    var lineStart = 0;
    void endLine(int end) {
      if (end <= lineStart) return;
      lines.add((
        text: text.substring(lineStart, end).trimRight(),
        left: switch (top < iconSize) {
          true => iconSize,
          false => 0.0,
        },
        top: top,
      ));
      lineStart = end;
    }

    var start = 0;
    for (final (pieceWidth, trailing, end) in _pieces(built, text)) {
      final fits = used + pieceWidth - trailing <= room(top);
      if (!fits && used > 0) {
        endLine(start);
        top += lineHeight;
        used = 0;
      }
      // A line beside the icon too narrow for its first word moves down
      // below the icon.
      final besideIcon = top < iconSize;
      if (used == 0 && besideIcon && pieceWidth - trailing > room(top)) {
        top = iconSize;
      }
      used += pieceWidth;
      start = end;
    }
    endLine(text.length);
    final shown = (
      lines: lines,
      lineHeight: lineHeight,
      height: math.max(iconSize, top + lineHeight),
      // An inline block stands on the baseline of its last line.
      baseline: top + (lineHeight - content) / 2 + area.ascent,
    );
    built.dispose();
    if (_lines.length > 256) _lines.clear();
    return _lines[key] = shown;
  }

  /// The pieces [text] breaks into, after spaces and hyphens, laid out in
  /// [built] after the icon: how wide each is, how much of that is the
  /// spaces it ends in and where it ends in [text].
  static Iterable<(double, double, int)> _pieces(
    ui.Paragraph built,
    String text,
  ) sync* {
    var start = 0;
    for (final match in _breakAfter.allMatches(text)) {
      final end = match.end;
      if (end <= start) continue;
      final piece = text.substring(start, end);
      // The icon stands before the text, one character of the paragraph.
      final boxes = built.getBoxesForRange(1 + start, 1 + end);
      final trimmed = piece.trimRight();
      final pieceWidth = switch (boxes.isEmpty) {
        true => 0.0,
        false => boxes.last.right - boxes.first.left,
      };
      final trailing = switch (trimmed.length == piece.length) {
        true => 0.0,
        false => _spaceWidth(built, 1 + start + trimmed.length, 1 + end),
      };
      yield (pieceWidth, trailing, end);
      start = end;
    }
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
