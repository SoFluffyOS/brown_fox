import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/arabic_joining.dart';
import 'package:fluffy_render/src/layout/first_line_styles.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/line_plan.dart';
import 'package:fluffy_render/src/layout/middle_dots.dart';
import 'package:fluffy_render/src/layout/punctuation_trim.dart';
import 'package:fluffy_render/src/layout/reading_direction.dart';
import 'package:fluffy_render/src/text/bidi/bidi.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/native_number.dart';
import 'package:fluffy_render/src/text/system_fonts/system_fonts.dart';
import 'package:fluffy_render/src/text/text_shadows.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// A stretch of text, from [start] up to [end] in a paragraph, set in the
/// style [text], and the decorating boxes whose lines run along it,
/// outermost first.
typedef DecoratedStretch = ({
  int start,
  int end,
  ComputedStyle text,
  List<ComputedStyle> boxes,
});

/// Where a placeholder stands in its line: on the baseline, raised by its
/// baseline offset, or against the top or the bottom of the line box, as
/// `vertical-align: top` and `bottom` place a box once the rest of the line
/// is known.
enum LineAlign { baseline, lineTop, lineBottom }

/// What a script holds, in order, for working out its line boxes.
abstract interface class ScriptVisitor {
  /// An inline box opens: [style] is its style, or `null` for a push that
  /// only changes how text is drawn.
  void push(ComputedStyle? style);

  void pop();

  /// A run of text.
  void text(String text);

  /// A placeholder [height] tall whose top is [baselineOffset] above the
  /// baseline, aligned as [align] says; a spacer only marks room.
  void placeholder(
    double height,
    double baselineOffset,
    LineAlign align, {
    required bool spacer,
    bool raises = false,
  });
}

/// The first formatted line of a paragraph in its `::first-line` styles:
/// where in the text it ends, what each style written on it becomes, and
/// whether a line break is forced there, as text after it, smaller in the
/// block's styles, would otherwise move up onto it.
typedef FirstLine = ({int end, FirstLineRestyle restyle, bool breaks});

/// What a paragraph is made of, written down before any native object exists:
/// the block's style, then styles pushed and popped and text added. Two
/// scripts that match make the same paragraph, so the numbers one yielded
/// serve the other, and a native paragraph is built from a script only when
/// those numbers are not known.
final class ParagraphScript {
  ParagraphScript(
    this._styles,
    this.blockStyle, {
    required this.ellipsis,
    required this.strut,
    this.clampLines = 0,
    this.lineWidth = double.infinity,
    this.quirks = false,
    FirstLine? firstLine,
  }) : _firstLine = firstLine {
    _root = _styles.freshBoxes.box(blockStyle);
    pushStyle(blockStyle);
  }

  /// The first line in its `::first-line` styles, while the text written
  /// has not reached its end; `null` once it has, or with no such styles.
  FirstLine? _firstLine;

  /// The pushes open while the first line is written, as they were asked
  /// for: three entries each, the op, the style or [_none] and the salt of
  /// its shape hash. They are opened again as asked for where the line ends.
  final List<Object> _firstOpen = [];

  /// The style [style], of the element [node], is written in: its first
  /// line's where the text written is still on the first line.
  ComputedStyle _styleFor(
    ComputedStyle style, [
    int node = DocumentArena.noNode,
  ]) => switch (_firstLine) {
    final line? => line.restyle(style, node),
    null => style,
  };

  void _pushOf(
    int op,
    ComputedStyle style,
    int salt, [
    int node = DocumentArena.noNode,
  ]) {
    final used = _styleFor(style, node);
    if (_firstLine != null) _firstOpen.addAll([op, style, salt]);
    _record(op, used, _shapeOf(used) ^ salt);
  }

  /// Ends the first line's styles where the text about to be written at
  /// [_end] reaches the first line's end: the pushes open are closed and
  /// opened again in the styles asked for.
  void _leaveFirstLine() {
    final line = _firstLine;
    if (line == null || _end < line.end) return;
    _firstLine = null;
    final open = _firstOpen.length ~/ 3;
    for (var index = 0; index < open; index++) {
      _record(_pop, _none, 0);
    }
    for (var at = 0; at + 2 < _firstOpen.length; at += 3) {
      final op = _firstOpen[at] as int;
      switch (_firstOpen[at + 1]) {
        case final ComputedStyle style:
          _record(op, style, _shapeOf(style) ^ (_firstOpen[at + 2] as int));
        default:
          _record(op, _none, 0);
      }
    }
    _firstOpen.clear();
  }

  static const int _push = 0;
  static const int _pushPlain = 1;
  static const int _pushUndecorated = 2;
  static const int _pop = 3;
  static const int _text = 4;
  static const int _placeholder = 5;
  static const int _pushSmallCaps = 6;
  static const int _pushUpright = 7;
  static const int _pushRoom = 8;
  static const int _pushHangul = 9;

  static final ui.TextStyle _undecorated = ui.TextStyle(
    decoration: ui.TextDecoration.none,
  );

  final TextStyleBuilder _styles;

  /// What turns styles into text styles for the paragraph.
  TextStyleBuilder get styles => _styles;

  final ComputedStyle blockStyle;
  final bool ellipsis;
  final bool strut;

  /// The lines a `-webkit-line-clamp` cuts the paragraph to, the last ending
  /// in the [ellipsis] when text follows; 0 for lines cut by
  /// `text-overflow`, or none.
  final int clampLines;

  /// Whether `text-overflow: ellipsis` cuts each line that overflows the
  /// line box, which is drawn rather than left to the text engine: the
  /// paragraph is laid out as wide as its lines, and keeps them all.
  bool get cutsOverflow => ellipsis && clampLines == 0;

  /// The width of the line box the lines stand in, which the paragraph is
  /// laid out wider than when a word overflows it.
  final double lineWidth;

  /// Whether the document is in quirks mode, where the block's strut only
  /// counts on a line through text of the block's own.
  final bool quirks;
  final List<int> _ops = [];
  final List<Object> _args = [];
  var _shapeHash = 0;

  /// The shadow pass a paragraph built from the script draws, or `null` for
  /// the text itself: text takes the color of its shadow in that pass.
  TextShadowPass? shadowPass;

  /// The block's style and those of the inline boxes the script opens that
  /// have a `text-shadow`.
  List<ComputedStyle> get textShadowStyles {
    final found = <ComputedStyle>[];
    void add(ComputedStyle style) {
      if (style.rawAtom(Prop.textShadow) < 0) return;
      if (found.any((known) => identical(known, style))) return;
      found.add(style);
    }

    add(blockStyle);
    for (var index = 0; index < _ops.length; index++) {
      switch (_args[index]) {
        case final ComputedStyle style:
          add(style);
        case _Room(:final style):
          add(style);
      }
    }
    return found;
  }

  /// The offsets, ascending, of the spaces a native paragraph built from the
  /// script writes as line breaks to end their lines.
  List<int> forcedBreaks = const [];

  /// The `clear` keyword of each `<br>` that clears floats, by the offset
  /// of the line break it is written as: the line after it starts below
  /// those floats.
  final Map<int, int> clearBreaks = {};

  /// The `clear` keyword of the `<br>`s whose line break is the next one
  /// added.
  int clearNextBreak = Kw.none;

  /// Where the lines beside floats stand, `null` for a paragraph whose
  /// lines all stand at the start of its width. The spaces it ends lines at
  /// are among [forcedBreaks] too.
  LinePlan? floatPlan;

  /// How much wider than its glyph each space of a justified line stands, by
  /// its offset, for the lines of a paragraph with a word wider than its
  /// line, which are ended by breaks the text engine justifies no line at
  /// (see `LongWordLines.overflowing`). A [floatPlan]'s own stretches win.
  Map<int, double> justifiedSpaces = const {};

  /// How much wider than its glyph each space of a last line stands, by its
  /// offset, for `text-align-last: justify` (see `LastLineJustify`), on top
  /// of [justifiedSpaces].
  Map<int, double> lastLineSpaces = const {};

  /// How each line moves to its column in a multi-column container, two
  /// numbers a line (see [InlineRun.columnPlan]), or `null`.
  Float64List? columnPlan;

  /// The code unit the space at [offset], one of [forcedBreaks], is written
  /// as: a line separator where it ends a line beside a float.
  int breakUnitAt(int offset) => switch ((rewrites[offset], floatPlan)) {
    (final unit?, _) => unit,
    (null, final plan?) when plan.breaks.contains(offset) => LinePlan.separator,
    _ => 0x0A,
  };

  /// The code units written in place of the text's by passes over laid out
  /// lines, and the placeholders written with no room, so a paragraph built
  /// again from the script says the same.
  final Map<int, int> rewrites = {};
  final Set<int> emptied = {};

  /// Ends a line at the space the line that wrapped at [end] ends with, a
  /// space written as a line separator, so offsets stay as they are; a line
  /// that wrapped elsewhere than at a space is left to the text engine.
  /// Returns whether it was ended.
  bool endLineAt(int end) {
    final text = plainText;
    var next = end;
    while (next < text.length && text.codeUnitAt(next) == _space) {
      next++;
    }
    final space = next - 1;
    final wrappedAtSpace =
        next < text.length && space >= 0 && text.codeUnitAt(space) == _space;
    if (!wrappedAtSpace) return false;
    rewrites[space] = _lineSeparator;
    forcedBreaks = {...forcedBreaks, space}.toList()..sort();
    return true;
  }

  /// Whether the lines of `text-wrap: balance` text were broken as Chrome
  /// scores them, which leaves nothing for halving the width to do.
  bool scoreBalanced = false;

  /// Whether the last of the [clampLines] lines ends where it breaks
  /// unclamped, with the ellipsis drawn after it rather than by the text
  /// engine.
  bool endsClamped = false;

  /// Where the last of the [clampLines] lines ends when the text goes on
  /// past them, or -1: what follows is laid out on the lines it would have
  /// unclamped (see LaidParagraph), as Chrome lays it out.
  int clampEnd = -1;

  /// The ellipsis a clamped last line ends in, in the block's style, as
  /// Chrome draws it; laid out, for the caller to dispose.
  ui.Paragraph buildEllipsis() {
    final builder =
        ui.ParagraphBuilder(_styles.paragraphStyle(blockStyle, strut: false))
          ..pushStyle(
            _styles.cachedTextStyle(blockStyle, decorated: false),
          )
          ..addText('\u2026');
    final ellipsis = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // Laid out as wide as it is, so the block's alignment leaves it where it
    // is drawn.
    return ellipsis
      ..layout(ui.ParagraphConstraints(width: ellipsis.maxIntrinsicWidth));
  }

  /// How wide the hyphen a line ending at a soft hyphen draws is, in the
  /// block's style.
  late final double hyphenWidth = _measureHyphen();

  double _measureHyphen() {
    final builder =
        ui.ParagraphBuilder(_styles.paragraphStyle(blockStyle, strut: false))
          ..pushStyle(
            _styles.cachedTextStyle(blockStyle, decorated: false),
          )
          ..addText('-');
    final hyphen = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final width = hyphen.maxIntrinsicWidth;
    hyphen.dispose();
    return width;
  }

  static const int _space = 0x20;
  static const int _lineSeparator = 0x2028;

  /// [breaks] with the spaces [rewrites] writes as line breaks, ascending.
  List<int> withRewrites(Iterable<int> breaks) => switch (rewrites.isEmpty) {
    true => breaks.toList(),
    false => {...breaks, ...rewrites.keys}.toList()..sort(),
  };

  /// Whether the space at [offset] is written as a line break, as
  /// [forcedBreaks] lists.
  bool isForcedBreak(int offset) {
    var low = 0;
    var high = forcedBreaks.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      final at = forcedBreaks[middle];
      if (at == offset) return true;
      if (at < offset) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return false;
  }

  /// Whether text in it stands in an inline box with `opacity`, whose
  /// glyphs [build] fades.
  var _fades = false;

  /// Whether a placeholder is in it, a box or a spacer.
  var hasPlaceholders = false;

  /// Whether a box's placeholder is in it. Its size comes from boxes laid
  /// out on the way and its place is read back from the paragraph, so such
  /// a paragraph is never taken for another. A spacer, the padding, border
  /// and margin of an inline box, is a fixed size and compared as one.
  var hasBoxes = false;

  /// The root inline box of the lines: the block's strut.
  late final BoxExtent _root;

  /// The root inline box every line holds, in standards mode.
  BoxExtent get root => _root;

  /// Whether an inline box reaches further above or below the baseline
  /// than the root box, so some lines may stand taller than others.
  var hasTallBoxes = false;

  /// Whether every line is the root box alone: no placeholder, no inline
  /// box taller than the root, no text a taller font draws, standards mode.
  bool get linesAreUniform =>
      !hasPlaceholders && !hasTallBoxes && !quirks && !hasUsedFonts;

  /// The box every line holds whatever is on it: the root box in standards
  /// mode, none in quirks mode, where the root box counts only on lines
  /// with text of the block's own.
  BoxExtent? get lineFloor => switch (quirks) {
    true => null,
    false => _root,
  };

  /// The inline metrics boxes are measured with.
  InlineMetrics get metrics => _styles.boxes;

  /// The inline box of text in [style] inside a box in [parent]: centred
  /// half the parent's x-height above the baseline for `vertical-align:
  /// middle`, which moves the box though not its text, on the central
  /// baseline of its parent in vertical lines, on the baseline otherwise.
  BoxExtent inlineBox(ComputedStyle style, ComputedStyle parent) {
    final box = _styles.boxes.box(style);
    final shift = _styles.dropOf(style, parent);
    return (ascent: box.ascent - shift, descent: box.descent + shift);
  }

  /// Whether the paragraph depends on nothing but its script and width
  /// and holds no box, whose place a layout reads back from it.
  bool get isRepeatable =>
      !hasBoxes && edgeSuspects.isEmpty && !holdsClonedBoxes;

  /// Whether it holds inline boxes under `box-decoration-break: clone`,
  /// whose edges are written where its lines start inside them, which only
  /// a laid out paragraph tells.
  bool holdsClonedBoxes = false;

  /// Inline boxes whose edges the text may have put on the wrong sides of
  /// their lines, three numbers each: the box, and the first and the last
  /// offset its edges and what they hold cover. Their edges were written in
  /// the order the text around them reads, which is right for a box on one
  /// line but counts the wrong edge first in a box split over lines.
  final List<int> edgeSuspects = [];

  /// Pushes [style], the style of the element [node] when one is known,
  /// which tells the values it sets of its own on a first line.
  void pushStyle(ComputedStyle style, {int node = DocumentArena.noNode}) {
    _noteBox(_styleFor(style, node));
    _pushOf(_push, style, 0, node);
  }

  /// How far the text engine draws the glyphs of a line to the right of
  /// where Chrome does when the lines start at the left: it puts half the
  /// letter spacing before the first glyph of a line, where Chrome puts all
  /// of it after each, so every glyph of the line stands that much further
  /// along. Taken from the first glyph of the paragraph, which is the one the
  /// first line starts with; lines that are not aligned to the left do not
  /// move. Justified lines reading from the left start at the left too, and
  /// the text engine puts the half before them alike.
  double get glyphShift {
    final spacing = _firstSpacing();
    if (spacing == 0) return 0;
    final startsLeft = switch (TextStyleBuilder.textAlign(
      blockStyle.textAlign,
    )) {
      ui.TextAlign.left => true,
      ui.TextAlign.justify => blockStyle.keywordOf(Prop.direction) != Kw.rtl,
      _ => false,
    };
    return switch (startsLeft) {
      true => spacing / 2,
      false => 0,
    };
  }

  /// The letter spacing the first glyph is drawn with.
  double _firstSpacing() => firstGlyphSpacing(0, _end);

  /// Whether a glyph may be drawn with letter spacing: a style has some, or
  /// word spacing on text that draws a line, whose separators take it as
  /// letter spacing.
  bool spacesGlyphs = false;

  /// The letter spacing the first glyph from offset [from] up to [to] is
  /// drawn with, 0 with none there: its style's, with the word spacing of a
  /// separator that draws a line, as such a separator takes its word spacing
  /// as letter spacing. Boxes and spacers are passed over, as the text
  /// engine passes them over when it puts half that spacing before a line.
  double firstGlyphSpacing(int from, int to) {
    final stretches = _spacedStretches ??= _stretchesOfText();
    var low = 0;
    var high = stretches.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (stretches[middle].end <= from) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    if (low >= stretches.length) return 0;
    final stretch = stretches[low];
    final at = math.max(from, stretch.start);
    if (at >= to) return 0;
    final unit = stretch.text.codeUnitAt(at - stretch.start);
    if (_takesNoSpacing(unit)) return 0;
    final separator = unit == 0x20 || unit == 0xA0;
    return switch (separator) {
      true => stretch.separatorSpacing,
      false => stretch.spacing,
    };
  }

  List<_SpacedText>? _spacedStretches;

  /// How many code units the paragraph holds, a box or spacer one each.
  int get length => _end;

  List<_SpacedText> _stretchesOfText() {
    final open = <(ComputedStyle, bool)>[];
    final stretches = <_SpacedText>[];
    var offset = 0;
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push when arg is ComputedStyle:
          open.add((arg, true));
        case _pushPlain when arg is ComputedStyle:
          open.add((arg, false));
        case _pushRoom when arg is _Room:
          open.add((arg.style, false));
        case _pushSmallCaps || _pushUndecorated || _pushUpright || _pushHangul:
          if (open.isNotEmpty) open.add((open.last.$1, false));
        case _pop:
          if (open.isNotEmpty) open.removeLast();
        case _placeholder:
          offset++;
        case _text when arg is String:
          final start = offset;
          offset += arg.length;
          if (arg.isEmpty || open.isEmpty) continue;
          final (style, decorated) = open.last;
          final drawsLines = decorated && style.decorationLine != 0;
          final extra = switch (_isLoneSpaces(index, arg)) {
            true => _styles.loneSpaceExtra(style),
            false => 0.0,
          };
          if (extra != 0) spacesGlyphs = true;
          stretches.add(
            _SpacedText(
              start,
              arg,
              style.letterSpacing + extra,
              switch (drawsLines) {
                true => style.letterSpacing + extra + style.wordSpacing,
                false => style.letterSpacing + extra,
              },
            ),
          );
      }
    }
    return stretches;
  }

  List<DecoratedStretch>? _decorated;

  /// The stretches of text the decorating boxes of the script draw lines
  /// along, in order: text in the block and the inline boxes it holds,
  /// under each box with a `text-decoration-line`, outermost first. Boxes
  /// laid in the line take none, as decorations do not reach into atomic
  /// boxes, nor do the padding, border and margin of inline boxes.
  List<DecoratedStretch> get decoratedStretches =>
      _decorated ??= _decoratedStretches();

  List<DecoratedStretch> _decoratedStretches() {
    const none = <ComputedStyle>[];
    final open = <(ComputedStyle, List<ComputedStyle>)>[];
    final stretches = <DecoratedStretch>[];
    var offset = 0;
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push when arg is ComputedStyle:
          final outer = switch (open) {
            [..., (_, final boxes)] => boxes,
            _ => none,
          };
          final decorates = arg.decorationLine != 0 && arg.isVisible;
          open.add((
            arg,
            switch (decorates) {
              true => [...outer, arg],
              false => outer,
            },
          ));
        case _pushPlain when arg is ComputedStyle:
          open.add((arg, none));
        case _pushRoom when arg is _Room:
          open.add((
            arg.style,
            switch ((arg.edge, open)) {
              (false, [..., (_, final boxes)]) => boxes,
              _ => none,
            },
          ));
        case _pushUndecorated:
          open.add((open.lastOrNull?.$1 ?? blockStyle, none));
        case _pushSmallCaps || _pushUpright || _pushHangul:
          if (open.lastOrNull case final last?) open.add(last);
        case _pop:
          if (open.isNotEmpty) open.removeLast();
        case _placeholder:
          offset++;
        case _text when arg is String:
          final start = offset;
          offset += arg.length;
          final (text, boxes) = open.lastOrNull ?? (blockStyle, none);
          if (arg.isEmpty) continue;
          final last = stretches.lastOrNull;
          final continues =
              last != null &&
              last.end == start &&
              identical(last.text, text) &&
              identical(last.boxes, boxes);
          if (continues) {
            stretches.last = (
              start: last.start,
              end: offset,
              text: text,
              boxes: boxes,
            );
            continue;
          }
          stretches.add((start: start, end: offset, text: text, boxes: boxes));
      }
    }
    return stretches;
  }

  void _noteBox(ComputedStyle style) {
    if (hasTallBoxes || identical(style, blockStyle)) return;
    final box = inlineBox(style, blockStyle);
    final off = _styles.dropOf(style, blockStyle) != 0;
    if (off || style.keywordOf(Prop.verticalAlign) == Kw.middle) {
      hasTallBoxes = true;
      return;
    }
    hasTallBoxes =
        box.ascent > _root.ascent + _slack ||
        box.descent > _root.descent + _slack;
  }

  static const double _slack = 1e-6;

  /// Pushes [style] for the capitals that stand in for lowercase letters.
  void pushSmallCaps(ComputedStyle style) =>
      _pushOf(_pushSmallCaps, style, 0x5CA9);

  /// Pushes [style] without the text decoration, for the spacing around text.
  void pushPlainStyle(ComputedStyle style) {
    _noteBox(_styleFor(style));
    _pushOf(_pushPlain, style, 0);
  }

  /// Pushes a style that only removes the decoration, so boxes inside a link
  /// are not underlined.
  void pushUndecorated() {
    if (_firstLine != null) _firstOpen.addAll([_pushUndecorated, _none, 0]);
    _record(_pushUndecorated, _none, 0);
  }

  void pop() {
    if (_firstLine != null && _firstOpen.length >= 3) {
      _firstOpen.length -= 3;
    }
    _record(_pop, _none, 0);
  }

  /// Pushes the style of CJK glyphs set upright in vertical lines: [style]
  /// unseen, as they advance down the line as far as across it. The glyphs
  /// are drawn afterwards, as [uprights] lists them.
  void pushUpright(ComputedStyle style) => _pushOf(_pushUpright, style, 0x0B1D);

  /// Pushes the style of Hangul syllables set upright in vertical lines:
  /// [style] unseen, spaced so each advances an em, as it does down the
  /// line, however far it advances across.
  void pushHangul(ComputedStyle style) => _pushOf(_pushHangul, style, 0x0B1E);

  /// The stretches of upright glyphs, in paragraph order, each a run of
  /// glyphs in one style that advance alike down the line.
  final List<UprightStretch> uprights = [];

  /// Whether the paragraph's lines read from the right.
  bool get readsRight => blockStyle.keywordOf(Prop.direction) == Kw.rtl;

  /// How the last letter written reads: 1 from the right, -1 from the left,
  /// 0 while there is none.
  int lastReading = 0;

  /// The `<br>` elements of the paragraph, in order, and the offset of the
  /// line break each is written as, or of the end of the text for one that
  /// ends it and writes none.
  final List<int> breakElements = [];
  final List<int> breakElementOffsets = [];

  /// The offsets, ascending, of the ends of inline boxes written after a
  /// space, which hang with it at the end of a line (see `InlineBuilder`).
  final List<int> hangingEdges = [];

  /// The line breaks written where a space stood before the ends of boxes
  /// that close a line, or where spaces are kept the first of those ends,
  /// each with how wide the ends are: they take room on the line, which the
  /// line is moved by for its alignment (see `EdgeLineEnds`).
  Map<int, double> edgeEnds = const {};

  /// The out-of-flow boxes met in the text, in order, each with three
  /// numbers in [outOfFlowNotes]: the length of the text written before it,
  /// the line breaks waiting to be written there and 1 when a collapsible
  /// space was waiting too, as both are written after it.
  final List<int> outOfFlowElements = [];
  final List<int> outOfFlowNotes = [];

  /// The offsets, ascending, of the line breaks written right after a
  /// letter that reads from the right, whose lines the text engine may draw
  /// off where their metrics stand (see `LineGeometry`).
  final List<int> rtlBreaks = [];

  /// The styles open where text is added, innermost last, whose fonts draw
  /// it.
  final List<ComputedStyle> _fontStyles = [];

  ComputedStyle get _fontStyle => switch (_fontStyles) {
    [..., final last] => last,
    _ => blockStyle,
  };

  /// Whether the last thing written is a space of text, which the end of
  /// a box written next hangs after where spaces are kept.
  bool endsInSpace = false;

  /// Whether a word joiner keeps an inline element set apart as a box with
  /// the text it touches (see `GluedLines`).
  bool gluesBoxes = false;

  /// The offsets a line may not end at: either side of an atomic box in
  /// text that does not wrap (see `GluedLines`).
  final Set<int> keptBreaks = {};

  /// The last code unit of text written, or -1 when a box or a spacer was
  /// written after it.
  int lastUnit = -1;

  /// The code unit written before [lastUnit], -1 for none.
  int unitBeforeLast = -1;

  /// Whether an atomic inline box was the last thing written, with no text
  /// or spacer after it.
  bool endsInBox = false;

  /// Whether the text holds a fullwidth punctuation mark that may be set
  /// half wide (see `PunctuationTrim`).
  bool mayTrimPunctuation = false;

  /// The opening marks that start a line set half wide, as
  /// `text-spacing-trim` asks.
  Set<int> lineStartHalves = const {};

  /// The closing marks that end a line set half wide, as
  /// `text-spacing-trim` lets them where they would not fit whole.
  Set<int> lineEndHalves = const {};

  /// The offsets of the punctuation marks set half wide: by the marks beside
  /// them, and at the start of a line.
  Set<int> get halfWidths {
    if (!mayTrimPunctuation || uprights.isNotEmpty) return const {};
    if (blockStyle.keywordOf(Prop.textSpacingTrim) == Kw.spaceAll) {
      return const {};
    }
    if (_adjacentAt != _end) {
      _adjacentHalves = PunctuationTrim.adjacent(plainText);
      _adjacentAt = _end;
    }
    final edges = lineStartHalves.isEmpty && lineEndHalves.isEmpty;
    if (edges && partedMarks.isEmpty) return _adjacentHalves;
    return {
      ..._adjacentHalves.difference(partedMarks),
      ...lineStartHalves,
      ...lineEndHalves,
    };
  }

  /// The opening marks a wrap parted from the mark before, which start a
  /// line whole.
  Set<int> partedMarks = const {};

  Set<int> _adjacentHalves = const {};
  int _adjacentAt = -1;

  /// Whether the text holds a middle dot (see [MiddleDots]).
  bool holdsMiddleDot = false;

  /// The offsets of the middle dots Chrome shapes in a run of their own,
  /// without the language's forms (see [MiddleDots]).
  Set<int> get ownRunDots {
    if (!holdsMiddleDot) return const {};
    if (_dotsAt != _end) {
      _dots = MiddleDots.ownRuns(plainText);
      _dotsAt = _end;
    }
    return _dots;
  }

  Set<int> _dots = const {};
  int _dotsAt = -1;

  void addText(String text) {
    if (_firstLine case final line?) {
      final cut = line.end - _end;
      if (cut > 0 && cut < text.length) {
        _writeText(text.substring(0, cut));
        _leaveFirstLine();
        _writeText(text.substring(cut));
        return;
      }
      _leaveFirstLine();
    }
    _writeText(text);
  }

  void _writeText(String text) {
    if (text.isNotEmpty) {
      unitBeforeLast = switch (text.length > 1) {
        true => text.codeUnitAt(text.length - 2),
        false => lastUnit,
      };
      lastUnit = text.codeUnitAt(text.length - 1);
      endsInSpace = lastUnit == 0x20;
      endsInBox = false;
    }
    if (!mayTrimPunctuation) mayTrimPunctuation = _holdsTrimmable(text);
    if (!holdsMiddleDot) holdsMiddleDot = MiddleDots.holdsDot(text);
    // Characters none of the style's fonts has are drawn by the faces
    // Chrome falls back to, loaded before the paragraph is built.
    final fonts = _styles.fonts;
    if (fonts.platform != null) {
      _styles.prepareText(text, _fontStyle);
      if (text.isNotEmpty) _pieces.add((_end, text, _fontStyle));
    }
    _record(_text, text, text.hashCode);
    if (clearNextBreak != Kw.none) {
      final at = text.indexOf('\n');
      if (at >= 0) {
        clearBreaks[_end + at] = clearNextBreak;
        clearNextBreak = Kw.none;
      }
    }
    if (text.contains('\n')) _noteRtlBreaks(text);
    final reading = ReadingDirection.ofLast(text);
    if (reading != 0) lastReading = reading;
    final start = _end;
    _end += text.length;
    // Where a line starts is only looked at once a tab asks how far along
    // its line it is; from then on it is kept up as text is added.
    if (!_tracking) return;
    _noteLines(text, start);
  }

  static bool _holdsTrimmable(String text) {
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit >= 0x3001 && PunctuationTrim.mayTrim(unit)) return true;
    }
    return false;
  }

  /// Notes the line breaks of [text], about to be added, that follow a
  /// letter reading from the right.
  void _noteRtlBreaks(String text) {
    var reading = lastReading;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x0A) {
        if (reading == 1) rtlBreaks.add(_end + index);
        continue;
      }
      final letter = ReadingDirection.of(unit);
      if (letter != 0) reading = letter;
    }
  }

  /// Keeps the last line up for [text], the operation just recorded, which
  /// starts at offset [start].
  void _noteLines(String text, int start) {
    final lastBreak = text.lastIndexOf('\n');
    if (lastBreak >= 0) {
      _lineBreakAt = start + lastBreak + 1;
      _lineOpIndex = _ops.length - 1;
      _lineOpStart = start;
      _lineStack = List.of(_openOps);
      _lineX = 0;
      _lineKnown = true;
    }
    final tail = text.substring(lastBreak + 1);
    if (tail.isEmpty || !_lineKnown) return;
    switch (_openWidthOf(tail)) {
      case final known?:
        _lineX += known;
      case null:
        _lineKnown = false;
    }
  }

  /// Finds where the last line starts by looking back over the operations,
  /// when no text has been followed until now.
  void _findLastLine() {
    var at = _end;
    for (var index = _ops.length - 1; index >= 0; index--) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _text when arg is String:
          at -= arg.length;
          final lastBreak = arg.lastIndexOf('\n');
          if (lastBreak < 0) continue;
          _lineBreakAt = at + lastBreak + 1;
          _lineOpIndex = index;
          _lineOpStart = at;
          _lineStack = _openAt(index);
          return;
        case _placeholder:
          at--;
      }
    }
    _lineBreakAt = 0;
    _lineOpIndex = 0;
    _lineOpStart = 0;
    _lineStack = const [];
  }

  /// The operations of the styles open just before operation [index].
  List<int> _openAt(int index) {
    final open = <int>[];
    for (var at = 0; at < index; at++) {
      switch (_ops[at]) {
        case _push || _pushPlain || _pushUndecorated:
          open.add(at);
        case _pushSmallCaps || _pushUpright || _pushHangul || _pushRoom:
          open.add(at);
        case _pop:
          if (open.isNotEmpty) open.removeLast();
      }
    }
    return open;
  }

  /// The width of [text] in the innermost style open, or `null` when it is
  /// not worked out that way: text set apart in its own styles, or with
  /// word spacing, is shaped in pieces.
  double? _openWidthOf(String text) {
    final op = switch (_openOps.isEmpty) {
      true => -1,
      false => _openOps.last,
    };
    if (op < 0) return _styles.textWidth(blockStyle, text);
    final style = _args[op];
    final plain = _ops[op] == _push || _ops[op] == _pushPlain;
    if (!plain || style is! ComputedStyle || style.wordSpacing != 0) {
      return null;
    }
    return _styles.textWidth(style, text);
  }

  /// Where the text so far ends, in the paragraph's offsets.
  var _end = 0;

  /// The offset the last line starts at, the operation holding the line
  /// break and the offset it starts at, and the operations of the styles
  /// open there, so the last line is built without the lines before it.
  var _lineBreakAt = 0;
  var _lineOpIndex = 0;
  var _lineOpStart = 0;
  var _lineStack = const <int>[];
  late final List<int> _openOps = [];

  /// Whether how far across the last line the script has gone, [_lineX], is
  /// known, and whether it is kept up as text is added: it is from the first
  /// time it is asked for, which is laid out for.
  var _lineKnown = false;
  var _tracking = false;
  var _lineX = 0.0;

  /// How far across the last line the script has gone: what it holds since
  /// its last line break, laid out unwrapped.
  double widthOfLastLine() {
    if (_lineKnown && _tracking) return _lineX;
    if (!_tracking) {
      _findLastLine();
      _openOps
        ..clear()
        ..addAll(_openAt(_ops.length));
    }
    final paragraph = build(lastLine: true)
      ..layout(const ui.ParagraphConstraints(width: 100000));
    final width = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    _tracking = true;
    _lineKnown = true;
    return _lineX = width;
  }

  /// The text written, each piece from its offset in the paragraph with the
  /// style its font is of, `null` for a box, which ends the text shaped
  /// together.
  final List<(int, String, ComputedStyle?)> _pieces = [];

  static const String _objectReplacement = '\uFFFC';

  /// The stretches of the paragraph Chrome draws with another face than
  /// their text style names first, as Chrome shapes text of one font
  /// together and picks the faces of what its fonts lack (see
  /// [TextStyleBuilder.hintedFaces]), with the face and the style of the
  /// text, in order.
  List<(int, int, String, ComputedStyle)> get hintedFaces =>
      _hinted ??= _withReshaped(_findHinted());
  List<(int, int, String, ComputedStyle)>? _hinted;

  /// The stretches shaped again on their own at the starts of lines (see
  /// [PunctuationTrim.trimmed]).
  final List<(int, int)> _reshaped = [];

  /// Takes the faces of each of [ranges] from what it holds alone, as
  /// Chrome shapes the start of a line again. Whether any range is new.
  bool reshapeAlone(List<(int, int)> ranges) {
    var added = false;
    for (final range in ranges) {
      if (range.$2 <= range.$1 || _reshaped.contains(range)) continue;
      _reshaped.add(range);
      added = true;
    }
    if (added) _hinted = null;
    return added;
  }

  List<(int, int, String, ComputedStyle)> _withReshaped(
    List<(int, int, String, ComputedStyle)> found,
  ) {
    if (_reshaped.isEmpty) return found;
    final out = <(int, int, String, ComputedStyle)>[];
    for (final stretch in found) {
      var (start, end, face, style) = stretch;
      for (final (from, to) in _reshaped) {
        if (to <= start || from >= end) continue;
        if (from > start) out.add((start, from, face, style));
        start = math.max(start, to);
      }
      if (start < end) out.add((start, end, face, style));
    }
    for (final (from, to) in _reshaped) {
      final style = fontStyleAt(from);
      if (style == null) continue;
      final text = plainText.substring(from, to);
      for (final (a, b, face) in _styles.hintedFaces(text, style)) {
        _noteJoined(text, a, from + a);
        _noteEmojiForm(text, a, b, from + a);
        out.add((from + a, from + b, face, style));
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  /// The style the font of the text at [offset] is of, when the page is
  /// drawn with the system's fonts.
  ComputedStyle? fontStyleAt(int offset) {
    for (final (start, text, style) in _pieces) {
      if (offset >= start && offset < start + text.length) return style;
    }
    return null;
  }

  List<(int, int, String, ComputedStyle)> _findHinted() {
    if (_pieces.isEmpty) return const [];
    final found = <(int, int, String, ComputedStyle)>[];
    var index = 0;
    while (index < _pieces.length) {
      final (start, _, style) = _pieces[index];
      if (style == null) {
        index++;
        continue;
      }
      final text = StringBuffer();
      var end = index;
      var reach = start;
      while (end < _pieces.length) {
        final (at, piece, pieceStyle) = _pieces[end];
        final together =
            at == reach &&
            pieceStyle != null &&
            _sameFont(pieceStyle, style) &&
            !piece.contains('\n');
        if (!together && end > index) break;
        text.write(piece);
        reach = at + piece.length;
        end++;
        if (!together) break;
      }
      index = end;
      final written = text.toString();
      for (final (from, to, face) in _styles.hintedFaces(written, style)) {
        _noteJoined(written, from, start + from);
        _noteEmojiForm(written, from, to, start + from);
        found.add((start + from, start + to, face, style));
      }
    }
    return found;
  }

  /// Whether the text op at [index], [text], is spaces alone between the
  /// push and the pop of its style: a run the text engine shapes in no
  /// script (see [TextStyleBuilder.loneSpaceExtra]).
  bool _isLoneSpaces(int index, String text) {
    if (text.isEmpty || index == 0 || index + 1 >= _ops.length) return false;
    if (_ops[index - 1] != _push || _ops[index + 1] != _pop) return false;
    for (var at = 0; at < text.length; at++) {
      final unit = text.codeUnitAt(at);
      if (unit != 0x20 && unit != 0xA0) return false;
    }
    return true;
  }

  /// The offsets of the stretches of [hintedFaces] that start with a
  /// zero-width joiner, written in their face ahead of every other: the
  /// joiner is drawn in the face of the letters after it, which it keeps
  /// joined to the text before (see [ArabicJoining]).
  final Set<int> _joinedStarts = {};

  void _noteJoined(String text, int at, int offset) {
    if (text.codeUnitAt(at) != ArabicJoining.zeroWidthJoiner) return;
    _joinedStarts.add(offset);
  }

  /// The offsets of the stretches of [hintedFaces] a variation selector
  /// asks the emoji form of, drawn in the color emoji face ahead of the
  /// page's fonts (see [PlatformFontChoices.hintedFaces]).
  final Set<int> _emojiFormStarts = {};

  void _noteEmojiForm(String text, int from, int to, int offset) {
    for (var index = from; index < to; index++) {
      if (text.codeUnitAt(index) != EmojiPresentation.selector) continue;
      _emojiFormStarts.add(offset);
      return;
    }
  }

  /// Whether the character at [offset] is of an emoji sequence drawn in
  /// its emoji form, its face (see [hintedFaceAt]) ahead of every family.
  bool emojiFormAt(int offset) {
    final stretch = _stretchAt(offset);
    return stretch != null && _emojiFormStarts.contains(stretch.$1);
  }

  /// Whether text in [a] and [b] is drawn in one font, as Chrome shapes it
  /// in one piece.
  bool _sameFont(ComputedStyle a, ComputedStyle b) =>
      identical(a, b) ||
      (_styles.familyList(a) == _styles.familyList(b) &&
          a.fontSize == b.fontSize &&
          a.fontWeight == b.fontWeight &&
          a.isItalic == b.isItalic);

  /// The face Chrome draws the character at [offset] with where it is not
  /// the first its text style names, else `null`.
  String? hintedFaceAt(int offset) => _stretchAt(offset)?.$3;

  (int, int, String, ComputedStyle)? _stretchAt(int offset) {
    final stretches = hintedFaces;
    if (stretches.isEmpty) return null;
    var low = 0;
    var high = stretches.length - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final stretch = stretches[middle];
      if (offset < stretch.$1) {
        high = middle - 1;
        continue;
      }
      if (offset >= stretch.$2) {
        low = middle + 1;
        continue;
      }
      return stretch;
    }
    return null;
  }

  /// A tab [width] across, which takes the room of one code unit, that
  /// reaches the next of the stops [tab] says.
  void addTab(double width, TabStops tab) {
    _tabs.add(_Tab(_ops.length, _end, tab, width));
    addSpacer(width, hash: _tabHash);
  }

  static const int _tabHash = 0x7AB;

  /// The tabs written, which stand where the room to a stop was worked out
  /// from the line unwrapped.
  final List<_Tab> _tabs = [];

  /// Whether a tab is in it.
  bool get hasTabs => _tabs.isNotEmpty;

  /// Sets the width of each tab to reach the next stop from where [laid], a
  /// paragraph built from this script, put it on its line: the width was
  /// worked out from the line as it is without wrapping. Returns whether any
  /// changed, so the paragraph must be built again.
  bool settleTabs(ui.Paragraph laid) {
    var changed = false;
    for (final tab in _tabs) {
      final boxes = laid.getBoxesForRange(tab.at, tab.at + 1);
      if (boxes.isEmpty) continue;
      final line = laid.getLineNumberAt(tab.at);
      final lineLeft = switch (line) {
        final number? => laid.getLineMetricsAt(number)?.left ?? 0,
        null => 0.0,
      };
      final width = tab.stops.reach(boxes.first.left - lineLeft);
      if ((width - tab.width).abs() < _tabEpsilon) continue;
      if (!_setTabWidth(tab, width)) continue;
      changed = true;
    }
    return changed;
  }

  static const double _tabEpsilon = 0.01;

  bool _setTabWidth(_Tab tab, double width) {
    switch (_args[tab.op]) {
      case _Room(:final style, :final glued):
        if (_styles.cachedRoomStyle(style, width) == null) return false;
        _args[tab.op] = _Room(style, width, glued);
      case _Placeholder():
        _args[tab.op] = _Placeholder(
          width,
          _spacerHeight,
          0,
          LineAlign.baseline,
          spacer: true,
        );
      default:
        return false;
    }
    tab.width = width;
    return true;
  }

  /// Whether a glyph size gives a no-break room [width] across in [style].
  bool canRoom(ComputedStyle style, double width) =>
      _styles.cachedRoomStyle(style, width, glued: true) != null;

  /// A tab [width] across in [style] written as a space that advances so
  /// far, which the text engine hangs at the end of a line as it does any
  /// space, or `false` when no glyph size gives the advance and a spacer
  /// must do.
  ///
  /// With [glued] the room is a no-break space instead, the edge of an inline
  /// box, which the line breaker never parts from the word beside it, as
  /// Chrome has no break between a box's edge and the text it touches. An
  /// [edge] that is not glued is the end of a box after a space, which
  /// hangs with that space at the end of a line, as Chrome keeps the end of
  /// a box on the line of the space before it.
  bool addRoom(
    ComputedStyle style,
    double width, {
    bool glued = false,
    bool edge = false,
    TabStops? tab,
  }) {
    if (_styles.cachedRoomStyle(style, width, glued: glued) == null) {
      return false;
    }
    _leaveFirstLine();
    if (tab != null) _tabs.add(_Tab(_ops.length, _end, tab, width));
    _record(
      _pushRoom,
      _Room(style, width, glued, edge: edge),
      _shapeOf(style) ^
          switch ((glued, edge, tab)) {
            (_, _, TabStops()) => _tabHash,
            (true, _, _) => width.hashCode ^ 0xED6E,
            (false, true, _) => width.hashCode ^ 0xED6F,
            (false, false, _) => width.hashCode,
          },
    );
    _record(
      _text,
      switch (glued) {
        true => '\u00A0',
        false => ' ',
      },
      switch (glued) {
        true => 0xA0,
        false => 0x20,
      },
    );
    _record(_pop, _none, 0);
    if (_styles.fonts.platform != null) {
      _pieces.add((
        _end,
        switch (glued) {
          true => '\u00A0',
          false => ' ',
        },
        style,
      ));
    }
    if (edge && !glued) endsInHangingEdge = true;
    endsInSpace = false;
    _lineKnown = _lineKnown && _tracking;
    if (_lineKnown) _lineX += width;
    _end++;
    return true;
  }

  /// Whether the last thing written that takes room or shows is the end of
  /// a box hanging after a space, which the end of a box around it then
  /// hangs after too.
  bool endsInHangingEdge = false;

  /// Whether [op] with [arg] writes something that takes room or shows.
  static bool _shows(int op, Object arg) => switch (arg) {
    final String text => op == _text && !_controlsOnly(text),
    _ => op == _placeholder,
  };

  /// Whether [text] is only marks and controls that order bidirectional
  /// text, which take no room.
  static bool _controlsOnly(String text) {
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      final control =
          unit == 0x200E ||
          unit == 0x200F ||
          (unit >= 0x202A && unit <= 0x202E) ||
          (unit >= 0x2066 && unit <= 0x2069);
      if (!control) return false;
    }
    return true;
  }

  /// Whether some text in it is drawn by a font other than its style names
  /// that makes its inline box taller, as CJK text or emoji in a Latin font
  /// do with `line-height: normal`. Worked out the first time it is asked,
  /// which only laying out a native paragraph does.
  bool get hasUsedFonts =>
      _usedFonts ??= hintedFaces.isNotEmpty || _findUsedFonts();

  bool? _usedFonts;

  bool _findUsedFonts() {
    final open = <ComputedStyle?>[];
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push || _pushPlain when arg is ComputedStyle:
          open.add(arg);
        case _pushSmallCaps ||
            _pushUndecorated ||
            _pushUpright ||
            _pushHangul ||
            _pushRoom:
          open.add(null);
        case _pop:
          if (open.isNotEmpty) open.removeLast();
        case _text when arg is String:
          if (_drawsTaller(arg, _innermost(open))) return true;
      }
    }
    return false;
  }

  ComputedStyle _innermost(List<ComputedStyle?> open) {
    for (var depth = open.length - 1; depth >= 0; depth--) {
      if (open[depth] case final style?) return style;
    }
    return blockStyle;
  }

  /// Whether a font other than [style]'s draws some of [text] and reaches
  /// further than its inline box.
  bool _drawsTaller(String text, ComputedStyle style) {
    var lastGroup = -1;
    for (var index = 0; index < text.length; index++) {
      if (!InlineMetrics.mayFallBack(text.codeUnitAt(index))) continue;
      final (codePoint, length) = codePointAt(text, index);
      final group = InlineMetrics.groupOf(codePoint);
      if (group != lastGroup) {
        lastGroup = group;
        final sample = text.substring(index, index + length);
        if (metrics.usedFontBox(style, group, sample) != null) return true;
      }
      index += length - 1;
    }
    return false;
  }

  /// The code point at [index] of [text] and how many code units it takes.
  static (int, int) codePointAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    final pairs = unit & 0xFC00 == 0xD800 && index + 1 < text.length;
    if (!pairs) return (unit, 1);
    final low = text.codeUnitAt(index + 1);
    if (low & 0xFC00 != 0xDC00) return (unit, 1);
    return (0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00), 2);
  }

  /// A box [width] by [height] whose top stands [baselineOffset] above the
  /// baseline, or against the top or bottom of its line as [align] says,
  /// where [baselineOffset] is only where the text engine puts it.
  /// Where in the text the boxes stand that hold an inline element set
  /// apart to be raised or aligned, which Chrome lays out as text.
  final Set<int> inlineBoxes = {};

  /// The text of the inline elements set apart in boxes, by the offsets of
  /// their boxes, which their directions are read from.
  final Map<int, String> boxTexts = {};

  /// The inline elements set apart in boxes to be aligned with their line.
  final Set<int> alignedApart = {};

  /// Where in the text the last box added stands.
  int get lastBoxAt => _end - 1;

  void addPlaceholder(
    double width,
    double height, {
    required double baselineOffset,
    LineAlign align = LineAlign.baseline,
  }) {
    _leaveFirstLine();
    hasPlaceholders = true;
    hasBoxes = true;
    lastUnit = -1;
    endsInBox = true;
    _lineKnown = _lineKnown && _tracking;
    if (_lineKnown) _lineX += width;
    _pieces.add((_end, _objectReplacement, null));
    _end++;
    _record(
      _placeholder,
      _Placeholder(width, height, baselineOffset, align, spacer: false),
      0,
    );
  }

  /// The spacers of a negative `text-indent` by their offsets, with their
  /// widths: the line each starts reaches that much further back than the
  /// text engine's line metrics say.
  final Map<int, double> pullbacks = {};

  /// The room of a positive `text-indent` with no list marker that the text
  /// starts with, a spacer at offset 0 that the first piece of content stays
  /// on the line with (see `IndentedLines`), or 0 when there is none.
  double leadingIndent = 0;

  /// Room of [width] before the text of a line for `text-indent`; negative,
  /// the line starts that far before the content's start edge with as much
  /// more room, as a spacer of negative width gives it.
  ///
  /// With an [extent], the room is a box that reaches that far about the
  /// baseline and makes the line as tall: a list marker's.
  void addIndent(double width, {BoxExtent? extent}) {
    if (width < 0) pullbacks[_end] = width;
    if (_end == 0 && width > 0 && extent == null) leadingIndent = width;
    addSpacer(width, indent: true, extent: extent);
  }

  /// Where in the text the spacers stand that are not `text-indent`: the
  /// edges of inline boxes and tabs, which belong with the text beside them.
  final Set<int> edgeSpacers = {};

  /// The inline boxes that order their text with bidi controls of their
  /// own and whose edges are spacers, four offsets each: the spacer of the
  /// left edge, that of the right edge (-1 where the box has none), and
  /// where what the edges hold starts and ends. Their edges stand on the
  /// sides they name whichever way the line around them reads.
  final List<int> controlledBoxes = [];

  /// Room of [width] on the line that holds nothing, for the padding,
  /// border and margin of inline boxes and for `text-indent`.
  void addSpacer(
    double width, {
    int? hash,
    bool indent = false,
    BoxExtent? extent,
  }) {
    _leaveFirstLine();
    if (!indent) edgeSpacers.add(_end);
    hasPlaceholders = true;
    endsInSpace = false;
    lastUnit = -1;
    endsInBox = false;
    _lineKnown = _lineKnown && _tracking;
    if (_lineKnown) _lineX += width;
    _end++;
    final placeholder = switch (extent) {
      (:final ascent, :final descent) => _Placeholder(
        width,
        ascent + descent,
        ascent,
        LineAlign.baseline,
        spacer: true,
        raises: true,
      ),
      null => _Placeholder(
        width,
        _spacerHeight,
        0,
        LineAlign.baseline,
        spacer: true,
      ),
    };
    _record(
      _placeholder,
      placeholder,
      hash ?? Object.hash(width, extent),
    );
  }

  /// The paragraph's text as code units, a replacement character for each
  /// box or spacer, so an offset in it is an offset in the paragraph.
  String get plainText {
    final out = StringBuffer();
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _text when arg is String:
          // The space after a tab's room is the tab, the no-break space after
          // an edge's room the edge.
          final room = switch (index > 0 && _ops[index - 1] == _pushRoom) {
            true => _args[index - 1],
            false => null,
          };
          out.write(switch (room) {
            _Room(glued: true) || _Room(edge: true) => '\uFFFC',
            _Room() => '\t',
            _ => arg,
          });
        case _placeholder:
          out.write('\uFFFC');
      }
    }
    return out.toString();
  }

  /// The offsets of the inline boxes in [plainText], leaving out the
  /// spacers and the room of edges and tabs written there as boxes too.
  Set<int> get boxOffsets {
    final out = <int>{};
    var offset = 0;
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _text when arg is String:
          offset += arg.length;
        case _placeholder when arg is _Placeholder:
          if (!arg.spacer) out.add(offset);
          offset++;
      }
    }
    return out;
  }

  /// The offsets in [plainText] of the rooms of the edges of inline boxes
  /// glued to the text beside them, which the paragraph writes as no-break
  /// spaces: no place for a line to break, unlike a box.
  Set<int> get gluedRoomOffsets {
    final out = <int>{};
    var offset = 0;
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _text when arg is String:
          final glued = switch (index > 0 && _ops[index - 1] == _pushRoom) {
            true => switch (_args[index - 1]) {
              _Room(glued: true, edge: true) => true,
              _ => false,
            },
            false => false,
          };
          if (glued) out.add(offset);
          offset += arg.length;
        case _placeholder:
          offset++;
      }
    }
    return out;
  }

  /// The paragraph's text as the text engine reads its directions: a
  /// replacement character for each box or spacer and the space a tab or
  /// an edge's room is written as.
  String get bidiText {
    final out = StringBuffer();
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _text when arg is String:
          out.write(arg);
        case _placeholder:
          out.write(_objectReplacement);
      }
    }
    return out.toString();
  }

  /// Whether the text engine may set this paragraph's boxes in another
  /// order than the bidirectional algorithm does: it sets them as if
  /// they read from the left, which only differs in a paragraph that
  /// reads from the right or holds text that may.
  bool get mayMisorderBoxes {
    if (!hasPlaceholders) return false;
    if (readsRight) return true;
    for (final inner in boxTexts.values) {
      if (BidiClass.mayReadRight(inner)) return true;
    }
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      if (_ops[index] != _text || arg is! String) continue;
      if (BidiClass.mayReadRight(arg)) return true;
    }
    return false;
  }

  /// Tells [visitor] what the script holds, in order.
  void visit(ScriptVisitor visitor) {
    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push || _pushPlain when arg is ComputedStyle:
          visitor.push(arg);
        case _pushSmallCaps ||
            _pushUndecorated ||
            _pushUpright ||
            _pushHangul ||
            _pushRoom:
          visitor.push(null);
        case _pop:
          visitor.pop();
        case _text when arg is String:
          visitor.text(arg);
        case _placeholder when arg is _Placeholder:
          visitor.placeholder(
            arg.height,
            arg.baselineOffset,
            arg.align,
            spacer: arg.spacer,
            raises: arg.raises,
          );
      }
    }
  }

  /// A spacer's height, small enough not to change a line.
  static const double _spacerHeight = 0.01;

  static const Object _none = Object();

  void _record(int op, Object arg, int shapeHash) {
    _decorated = null;
    if (endsInHangingEdge && _shows(op, arg)) endsInHangingEdge = false;
    if (arg is ComputedStyle &&
        (op == _push || op == _pushPlain) &&
        arg.opacity < 1 &&
        arg.display == Kw.inline) {
      _fades = true;
    }
    if (arg is ComputedStyle &&
        (op == _push || op == _pushPlain) &&
        (arg.letterSpacing != 0 ||
            (arg.wordSpacing != 0 && arg.decorationLine != 0))) {
      spacesGlyphs = true;
    }
    switch (op) {
      case _push || _pushPlain || _pushSmallCaps || _pushUpright || _pushHangul
          when arg is ComputedStyle:
        _fontStyles.add(arg);
      case _pushRoom when arg is _Room:
        _fontStyles.add(arg.style);
      case _pushUndecorated:
        _fontStyles.add(_fontStyle);
      case _pop:
        if (_fontStyles.isNotEmpty) _fontStyles.removeLast();
    }
    if (_tracking) {
      switch (op) {
        case _push || _pushPlain || _pushUndecorated:
          _openOps.add(_ops.length);
        case _pushSmallCaps || _pushUpright || _pushHangul || _pushRoom:
          _openOps.add(_ops.length);
        case _pop:
          if (_openOps.isNotEmpty) _openOps.removeLast();
      }
    }
    _ops.add(op);
    _args.add(arg);
    _spacedStretches = null;
    _hinted = null;
    _shapeHash =
        ((_shapeHash * 0x01000193) ^ ((_shapeOp(op) << 46) ^ shapeHash)) &
        _hashMask;
  }

  /// The bits a shape hash keeps: as many as a JavaScript number holds
  /// exactly, so the package compiles for the web.
  static const int _hashMask = 0x1FFFFFFFFFFFFF;

  /// Pushing a style without its decoration shapes as pushing the style.
  static int _shapeOp(int op) => switch (op) {
    _pushPlain => _push,
    _ => op,
  };

  /// A hash of what shapes the text, equal for scripts that [shapesLike].
  int get shapeHash => _shapeHash;

  /// The part of [style] that decides how its text is shaped and broken
  /// into lines: the font, its size, weight and slant, letter spacing,
  /// wrapping and line height. Colour, decoration, shadows and alignment only change how
  /// the lines are drawn or placed.
  static int _shapeOf(ComputedStyle style) => Object.hash(
    style.fontFamilyAtom,
    style.fontSize,
    style.fontWeight,
    style.isItalic,
    style.letterSpacing,
    style.wordSpacing,
    style.whiteSpace,
    breaksLongWords(style),
    style.keywordOf(Prop.direction),
    style.kindOf(Prop.lineHeight),
    _lineHeight(style),
    _middle(style),
    _linesSeparators(style),
    _glyphsHash(style),
    style.keywordOf(Prop.textSpacingTrim),
    // The language picks the generic families and the fallback order.
    style.rawAtom(Prop.webkitLocale),
  );

  /// What else picks a style's glyphs and their advances: its OpenType
  /// features, variation settings and optical sizing.
  static int _glyphsHash(ComputedStyle style) => Object.hash(
    style.rawAtom(Prop.fontFeatureSettings),
    style.rawAtom(Prop.fontVariantAlternates),
    style.rawAtom(Prop.fontVariantNumeric),
    style.rawAtom(Prop.fontVariantLigatures),
    style.rawAtom(Prop.fontKerning),
    style.rawAtom(Prop.fontSynthesis),
    style.rawAtom(Prop.fontVariationSettings),
    style.keywordOf(Prop.fontOpticalSizing),
  );

  static bool _sameGlyphs(ComputedStyle a, ComputedStyle b) =>
      a.rawAtom(Prop.fontFeatureSettings) ==
          b.rawAtom(Prop.fontFeatureSettings) &&
      a.rawAtom(Prop.fontVariantAlternates) ==
          b.rawAtom(Prop.fontVariantAlternates) &&
      a.rawAtom(Prop.fontVariantNumeric) ==
          b.rawAtom(Prop.fontVariantNumeric) &&
      a.rawAtom(Prop.fontVariantLigatures) ==
          b.rawAtom(Prop.fontVariantLigatures) &&
      a.rawAtom(Prop.fontKerning) == b.rawAtom(Prop.fontKerning) &&
      a.rawAtom(Prop.fontSynthesis) == b.rawAtom(Prop.fontSynthesis) &&
      a.rawAtom(Prop.fontVariationSettings) ==
          b.rawAtom(Prop.fontVariationSettings) &&
      a.keywordOf(Prop.fontOpticalSizing) ==
          b.keywordOf(Prop.fontOpticalSizing);

  /// Whether the separators of [style] draw a line and take their word
  /// spacing as letter spacing, which the text engine shapes otherwise than
  /// the wider glyph an undecorated separator is set in.
  static bool _linesSeparators(ComputedStyle style) =>
      style.wordSpacing != 0 && style.decorationLine != 0;

  /// Whether a word wider than its line may break inside, for
  /// `overflow-wrap: break-word | anywhere` and
  /// `word-break: break-word | break-all`: such a word breaks where the
  /// paragraph is laid out, any other overflows its line.
  static bool breaksLongWords(ComputedStyle style) =>
      style.keywordOf(Prop.overflowWrap) != Kw.normal ||
      style.keywordOf(Prop.wordBreak) == Kw.breakWord ||
      LineBreakRules.breaksAll(style);

  /// Whether the box is centred with `vertical-align: middle`, which moves
  /// its box in the line.
  static bool _middle(ComputedStyle style) =>
      style.keywordOf(Prop.verticalAlign) == Kw.middle;

  static double _lineHeight(ComputedStyle style) =>
      switch (style.kindOf(Prop.lineHeight)) {
        ValueKind.number => style.numberOf(Prop.lineHeight),
        ValueKind.length => style.pxOf(Prop.lineHeight),
        _ => 0,
      };

  static bool _sameShape(ComputedStyle a, ComputedStyle b) =>
      identical(a, b) ||
      (a.fontFamilyAtom == b.fontFamilyAtom &&
          a.fontSize == b.fontSize &&
          a.fontWeight == b.fontWeight &&
          a.isItalic == b.isItalic &&
          a.letterSpacing == b.letterSpacing &&
          a.wordSpacing == b.wordSpacing &&
          a.whiteSpace == b.whiteSpace &&
          breaksLongWords(a) == breaksLongWords(b) &&
          a.keywordOf(Prop.direction) == b.keywordOf(Prop.direction) &&
          a.kindOf(Prop.lineHeight) == b.kindOf(Prop.lineHeight) &&
          _lineHeight(a) == _lineHeight(b) &&
          _middle(a) == _middle(b) &&
          _linesSeparators(a) == _linesSeparators(b) &&
          a.keywordOf(Prop.textSpacingTrim) ==
              b.keywordOf(Prop.textSpacingTrim) &&
          a.rawAtom(Prop.webkitLocale) == b.rawAtom(Prop.webkitLocale) &&
          _sameGlyphs(a, b));

  /// Whether [other] breaks into the same lines with the same metrics, even
  /// if it is drawn in other colours or decorations, so the numbers one
  /// paragraph's layout gave serve the other.
  bool shapesLike(ParagraphScript other) {
    if (_shapeHash != other._shapeHash || _ops.length != other._ops.length) {
      return false;
    }
    if (!_sameShape(blockStyle, other.blockStyle) ||
        ellipsis != other.ellipsis ||
        clampLines != other.clampLines ||
        strut != other.strut ||
        quirks != other.quirks) {
      return false;
    }
    // Where alignment puts the lines moves the boxes on them.
    final aligned = blockStyle.textAlign == other.blockStyle.textAlign;
    // Last lines another text-align-last puts elsewhere move all they hold.
    if (blockStyle.keywordOf(Prop.textAlignLast) !=
        other.blockStyle.keywordOf(Prop.textAlignLast)) {
      return false;
    }
    if (hasBoxes && !aligned) return false;
    for (var index = 0; index < _ops.length; index++) {
      if (_shapeOp(_ops[index]) != _shapeOp(other._ops[index])) return false;
      final mine = _args[index];
      final theirs = other._args[index];
      // A style pushed with its decoration and without it shapes alike
      // unless its separators draw lines.
      final decoratedAlike = _ops[index] == other._ops[index];
      if (!decoratedAlike && mine is ComputedStyle && _linesSeparators(mine)) {
        return false;
      }
      switch (mine) {
        case ComputedStyle() when theirs is ComputedStyle:
          if (!_sameShape(mine, theirs)) return false;
        case String():
          if (mine != theirs) return false;
        case _Placeholder() when theirs is _Placeholder:
          if (!mine.sameAs(theirs)) return false;
        case _Room() when theirs is _Room:
          if (!_sameShape(mine.style, theirs.style) ||
              mine.width != theirs.width ||
              mine.glued != theirs.glued ||
              mine.edge != theirs.edge) {
            return false;
          }
        default:
          if (!identical(mine, theirs)) return false;
      }
    }
    return true;
  }

  /// The script as runs of text in one shape each and the spacers between
  /// them, in order, when it holds nothing else: no box, small capitals or
  /// ellipsis. Neighbouring text that shapes alike forms one run, as a
  /// native paragraph shapes it in one go. `null` otherwise.
  List<StyledRun>? get styledRuns {
    if (hasBoxes || ellipsis || !strut) return null;
    final metrics = _styles.boxes;
    final stack = <ComputedStyle>[];
    // How far the boxes open at each depth reach, the root's included.
    final reach = <BoxExtent>[];
    final runs = <StyledRun>[];
    ComputedStyle? runStyle;
    BoxExtent? runReach;
    StringBuffer? runText;
    void close() {
      final style = runStyle;
      final text = runText;
      final extent = runReach;
      runStyle = null;
      runText = null;
      runReach = null;
      if (style == null || text == null || extent == null || text.isEmpty) {
        return;
      }
      runs.add(StyledRun.text(style, text.toString(), extent));
    }

    // In quirks mode text lifts its line to its own box alone.
    void open(ComputedStyle style) {
      final box = switch (stack.isEmpty) {
        true => metrics.box(style),
        false => inlineBox(style, stack.last),
      };
      stack.add(style);
      reach.add(switch (reach.isEmpty || quirks) {
        true => box,
        false => _wider(reach.last, box),
      });
    }

    for (var index = 0; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push || _pushPlain when arg is ComputedStyle:
          open(arg);
        case _pushUndecorated when stack.isNotEmpty:
          stack.add(stack.last);
          reach.add(reach.last);
        case _pop when stack.isNotEmpty:
          stack.removeLast();
          reach.removeLast();
        case _text when arg is String && stack.isNotEmpty:
          final style = stack.last;
          final extent = reach.last;
          final continues = switch ((runStyle, runReach)) {
            (final current?, final known?) =>
              _sameShape(current, style) && _sameExtent(known, extent),
            _ => false,
          };
          if (continues) {
            runText?.write(arg);
            continue;
          }
          close();
          runStyle = style;
          runReach = extent;
          runText = StringBuffer(arg);
        case _pushRoom
            when arg is _Room && (arg.glued || arg.edge) && reach.isNotEmpty:
          // The room, its space and the pop that ends it.
          close();
          runs.add(
            StyledRun.spacer(
              arg.width,
              switch (quirks) {
                true => null,
                false => reach.last,
              },
              hangs: !arg.glued,
            ),
          );
          index += 2;
        case _placeholder
            when arg is _Placeholder && !arg.raises && reach.isNotEmpty:
          close();
          runs.add(
            StyledRun.spacer(arg.width, switch (quirks) {
              true => null,
              false => reach.last,
            }),
          );
        default:
          return null;
      }
    }
    close();
    return runs;
  }

  static BoxExtent _wider(BoxExtent a, BoxExtent b) => (
    ascent: switch (a.ascent >= b.ascent) {
      true => a.ascent,
      false => b.ascent,
    },
    descent: switch (a.descent >= b.descent) {
      true => a.descent,
      false => b.descent,
    },
  );

  static bool _sameExtent(BoxExtent a, BoxExtent b) =>
      a.ascent == b.ascent && a.descent == b.descent;

  /// Whether [a] and [b] name the same font, size, weight and slant, so a
  /// native paragraph may shape their text as one stretch even where
  /// [shapeAlike] tells them apart.
  static bool sameFont(ComputedStyle a, ComputedStyle b) =>
      a.fontFamilyAtom == b.fontFamilyAtom &&
      a.fontSize == b.fontSize &&
      a.fontWeight == b.fontWeight &&
      a.isItalic == b.isItalic;

  /// Whether [a] and [b] measure words alike: as [shapeAlike], whatever
  /// their white space.
  static bool measureAlike(ComputedStyle a, ComputedStyle b) =>
      identical(a, b) ||
      (a.fontFamilyAtom == b.fontFamilyAtom &&
          a.fontSize == b.fontSize &&
          a.fontWeight == b.fontWeight &&
          a.isItalic == b.isItalic &&
          a.letterSpacing == b.letterSpacing &&
          a.wordSpacing == b.wordSpacing &&
          a.kindOf(Prop.lineHeight) == b.kindOf(Prop.lineHeight) &&
          _lineHeight(a) == _lineHeight(b) &&
          _sameGlyphs(a, b));

  /// A hash of what in [style] measures words, equal for styles that
  /// [measureAlike].
  static int measureHashOf(ComputedStyle style) => Object.hash(
    style.fontFamilyAtom,
    style.fontSize,
    style.fontWeight,
    style.isItalic,
    style.letterSpacing,
    style.wordSpacing,
    style.kindOf(Prop.lineHeight),
    _lineHeight(style),
    _glyphsHash(style),
  );

  /// Whether [a] and [b] shape text alike, as [shapesLike] compares styles.
  static bool shapeAlike(ComputedStyle a, ComputedStyle b) => _sameShape(a, b);

  /// A hash of what in [style] shapes text, equal for styles that
  /// [shapeAlike].
  static int shapeHashOf(ComputedStyle style) => _shapeOf(style);

  /// Builds the native paragraph the script describes. [rewritten] maps
  /// offsets in the paragraph's text to the code unit written there instead,
  /// for line breaks forced where a space stood, so offsets stay as they are;
  /// the placeholders at the offsets [emptied] holds take no room.
  /// With [lastLine], only what the script holds since its last line break
  /// is built, in the styles that were open there.
  ui.Paragraph build({
    Map<int, int>? rewritten,
    Set<int> emptied = const {},
    bool lastLine = false,
    bool justify = true,
    bool clamped = true,
  }) {
    final stretches = switch (floatPlan?.stretches) {
      final planned? when planned.isNotEmpty => planned,
      _ when lastLineSpaces.isEmpty => justifiedSpaces,
      _ when justifiedSpaces.isEmpty => lastLineSpaces,
      _ => {...justifiedSpaces, ...lastLineSpaces},
    };
    final marks = <int, ui.TextStyle>{
      for (final offset in ownRunDots) offset: MiddleDots.unlocalized,
      for (final offset in halfWidths) offset: PunctuationTrim.halfWide,
    };
    final changes = switch (floatPlan) {
      final plan? when plan.breaks.isNotEmpty => {
        for (final offset in plan.breaks) offset: LinePlan.separator,
        ...rewrites,
        ...?rewritten,
      },
      _ when rewrites.isNotEmpty => {...rewrites, ...?rewritten},
      _ => rewritten,
    };
    final empty = switch (this.emptied.isEmpty) {
      true => emptied,
      false => {...this.emptied, ...emptied},
    };
    final native = ui.ParagraphBuilder(
      _styles.paragraphStyle(
        blockStyle,
        ellipsis: ellipsis && clamped && clampLines > 0,
        maxLines: clampLines,
        strut: strut,
        justify: justify,
      ),
    );
    final tint = switch (shadowPass) {
      final pass? => _ShadowTint(native, _styles, pass, blockStyle),
      null => null,
    };
    final ui.ParagraphBuilder builder = tint ?? native;
    // The styles the builder has open, to know the word spacing of the text
    // being added: the style and whether it is decorated, null for the
    // pushes that take none of its own.
    final open = <(ComputedStyle, bool)?>[];
    final fader = switch (_fades) {
      true => _TextFader(_styles),
      false => null,
    };
    var at = 0;
    var first = 0;
    var from = 0;
    if (lastLine) {
      at = _lineOpStart;
      first = _lineOpIndex;
      from = _lineBreakAt;
      for (final pushed in _lineStack) {
        tint?.enter(_ops[pushed], _args[pushed]);
        _open(builder, open, _ops[pushed], _args[pushed]);
        fader?.opened(builder, _ops[pushed], _args[pushed]);
      }
    }
    for (var index = first; index < _ops.length; index++) {
      final arg = _args[index];
      switch (_ops[index]) {
        case _push ||
            _pushSmallCaps ||
            _pushPlain ||
            _pushUndecorated ||
            _pushUpright ||
            _pushHangul ||
            _pushRoom:
          tint?.enter(_ops[index], arg);
          _open(builder, open, _ops[index], arg);
          fader?.opened(builder, _ops[index], arg);
        case _pop:
          if (open.isNotEmpty) open.removeLast();
          fader?.closing(builder);
          builder.pop();
          tint?.leave();
        case _text when arg is String:
          final inside = switch (open.isEmpty) {
            true => (blockStyle, true),
            false => open.last,
          };
          final shown = switch (changes) {
            final changes? when changes.isNotEmpty => _rewrite(
              arg,
              at,
              changes,
            ),
            _ => arg,
          };
          final skipped = math.min(math.max(from - at, 0), shown.length);
          final start = at + skipped;
          at += arg.length;
          if (skipped == shown.length && shown.isNotEmpty) break;
          final added = shown.substring(skipped);
          final extra = switch (inside) {
            (final style, _) when _isLoneSpaces(index, added) =>
              _styles.loneSpaceExtra(style),
            _ => 0.0,
          };
          if (extra != 0 && inside != null) {
            builder.pushStyle(
              ui.TextStyle(
                letterSpacing: NativeNumber.finite(
                  inside.$1.letterSpacing + extra,
                ),
              ),
            );
          }
          _addFaced(builder, added, start, inside, marks, stretches);
          if (extra != 0 && inside != null) builder.pop();
        case _placeholder when arg is _Placeholder:
          at++;
          if (at <= from) break;
          builder.addPlaceholder(
            switch (empty.contains(at - 1)) {
              true => 0,
              false => NativeNumber.finite(arg.width),
            },
            NativeNumber.finite(arg.height),
            ui.PlaceholderAlignment.baseline,
            baseline: ui.TextBaseline.alphabetic,
            baselineOffset: NativeNumber.finite(arg.baselineOffset),
          );
      }
    }
    return builder.build();
  }

  /// Adds [text], which starts at offset [from], with the stretches Chrome
  /// draws in another face (see [hintedFaces]) in the style of that face.
  void _addFaced(
    ui.ParagraphBuilder builder,
    String text,
    int from,
    (ComputedStyle, bool)? inside,
    Map<int, ui.TextStyle> marks,
    Map<int, double> stretches,
  ) {
    final faced = hintedFaces;
    final to = from + text.length;
    var done = 0;
    if (faced.isNotEmpty && faced.first.$1 < to && faced.last.$2 > from) {
      for (final (start, end, face, style) in faced) {
        if (end <= from || start >= to) continue;
        final a = math.max(start, from) - from;
        final b = math.min(end, to) - from;
        if (a > done) {
          _addShown(
            builder,
            text.substring(done, a),
            from + done,
            inside,
            marks,
            stretches,
          );
        }
        final leading =
            _joinedStarts.contains(start) || _emojiFormStarts.contains(start);
        builder.pushStyle(switch (leading) {
          true => _styles.cachedLeadingFacedStyle(style, face),
          false => _styles.cachedFacedStyle(style, face),
        });
        _addShown(
          builder,
          text.substring(a, b),
          from + a,
          inside,
          marks,
          stretches,
        );
        builder.pop();
        done = b;
      }
    }
    if (done == 0) {
      _addShown(builder, text, from, inside, marks, stretches);
      return;
    }
    if (done < text.length) {
      _addShown(
        builder,
        text.substring(done),
        from + done,
        inside,
        marks,
        stretches,
      );
    }
  }

  void _addShown(
    ui.ParagraphBuilder builder,
    String text,
    int from,
    (ComputedStyle, bool)? inside,
    Map<int, ui.TextStyle> marks,
    Map<int, double> stretches,
  ) {
    if (stretches.isEmpty && marks.isNotEmpty) {
      _addMarked(builder, text, from, inside, marks);
      return;
    }
    if (stretches.isEmpty) {
      _addText(builder, text, inside);
      return;
    }
    _addStretched(builder, text, from, inside, stretches);
  }

  /// Opens the style [op] with argument [arg] records, in [builder] and
  /// [open].
  void _open(
    ui.ParagraphBuilder builder,
    List<(ComputedStyle, bool)?> open,
    int op,
    Object arg,
  ) {
    switch (op) {
      case _push when arg is ComputedStyle:
        open.add((arg, true));
        builder.pushStyle(_styles.cachedTextStyle(arg));
      case _pushSmallCaps when arg is ComputedStyle:
        open.add(null);
        builder.pushStyle(_styles.cachedSmallCapsStyle(arg));
      case _pushPlain when arg is ComputedStyle:
        open.add((arg, false));
        builder.pushStyle(_styles.cachedTextStyle(arg, decorated: false));
      case _pushUndecorated:
        open.add(null);
        builder.pushStyle(_undecorated);
      case _pushUpright when arg is ComputedStyle:
        open.add(null);
        builder.pushStyle(_styles.upright.room(arg));
      case _pushHangul when arg is ComputedStyle:
        open.add(null);
        builder.pushStyle(_styles.upright.hangulRoom(arg));
      case _pushRoom when arg is _Room:
        open.add(null);
        builder.pushStyle(
          _styles.cachedRoomStyle(arg.style, arg.width, glued: arg.glued) ??
              _styles.cachedTextStyle(arg.style),
        );
    }
  }

  /// [text], which starts at offset [from] of the paragraph, with the code
  /// units [changes] names written over it.
  static String _rewrite(String text, int from, Map<int, int> changes) {
    StringBuffer? out;
    for (var index = 0; index < text.length; index++) {
      final unit = changes[from + index] ?? text.codeUnitAt(index);
      if (unit == text.codeUnitAt(index) && out == null) continue;
      out ??= StringBuffer(text.substring(0, index));
      out.writeCharCode(unit);
    }
    return out?.toString() ?? text;
  }

  /// Adds [text], which starts at offset [from], with the spaces
  /// [stretches] names standing as much wider.
  void _addStretched(
    ui.ParagraphBuilder builder,
    String text,
    int from,
    (ComputedStyle, bool)? inside,
    Map<int, double> stretches,
  ) {
    if (inside == null) {
      _addText(builder, text, inside);
      return;
    }
    final (style, decorated) = inside;
    var done = 0;
    for (var index = 0; index < text.length; index++) {
      final extra = stretches[from + index];
      if (extra == null) continue;
      if (index > done) _addText(builder, text.substring(done, index), inside);
      builder
        ..pushStyle(
          _styles.stretchedSpaceStyle(style, extra, decorated: decorated),
        )
        ..addText(text[index])
        ..pop();
      done = index + 1;
    }
    if (done < text.length) _addText(builder, text.substring(done), inside);
  }

  /// Adds [text]. A zero-width space, which lets a line end where `break-spaces`
  /// text has a space, takes none of the letter spacing, as Chrome has no
  /// character there, so it is set in a style of its own.
  /// Adds [text], which starts at offset [from], with the characters
  /// [marks] names each in the style it gives: punctuation set half wide,
  /// a middle dot without the language's forms.
  void _addMarked(
    ui.ParagraphBuilder builder,
    String text,
    int from,
    (ComputedStyle, bool)? inside,
    Map<int, ui.TextStyle> marks,
  ) {
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      final mark = marks[from + index];
      if (mark == null) continue;
      if (index > start) {
        _addText(builder, text.substring(start, index), inside);
      }
      builder.pushStyle(mark);
      _addText(builder, text.substring(index, index + 1), inside);
      builder.pop();
      start = index + 1;
    }
    if (start < text.length) _addText(builder, text.substring(start), inside);
  }

  void _addText(
    ui.ParagraphBuilder builder,
    String text,
    (ComputedStyle, bool)? inside,
  ) {
    final emoji = switch (_styles.fonts.platform) {
      null => null,
      _ => EmojiPresentation.runsIn(text),
    };
    final style = inside?.$1 ?? blockStyle;
    final emojiStyle = switch (emoji) {
      null => null,
      _ => _styles.cachedEmojiStyle(style),
    };
    if (emoji == null || emojiStyle == null) {
      _addSegment(builder, text, inside);
      return;
    }
    var from = 0;
    for (final (start, end) in emoji) {
      if (start > from) {
        _addSegment(builder, text.substring(from, start), inside);
      }
      // A variation selector asks for the emoji form, which the color
      // emoji font draws ahead of the page's own fonts.
      final form = switch (_asksEmojiForm(text, start, end)) {
        true => _styles.cachedEmojiFormStyle(style),
        false => null,
      };
      builder.pushStyle(form ?? emojiStyle);
      _addSegment(builder, text.substring(start, end), inside);
      builder.pop();
      from = end;
    }
    if (from < text.length) _addSegment(builder, text.substring(from), inside);
  }

  static bool _asksEmojiForm(String text, int start, int end) {
    for (var index = start; index < end; index++) {
      if (text.codeUnitAt(index) == EmojiPresentation.selector) return true;
    }
    return false;
  }

  /// Adds [text], whose font is settled, to [builder].
  void _addSegment(
    ui.ParagraphBuilder builder,
    String text,
    (ComputedStyle, bool)? inside,
  ) {
    final spacing = switch (inside) {
      (final style, _) => style.letterSpacing,
      null => 0.0,
    };
    if (inside == null || spacing == 0 || !_holdsUnspaced(text)) {
      _addSpaced(builder, text, inside);
      return;
    }
    var from = 0;
    for (var at = 0; at < text.length; at++) {
      if (!_takesNoSpacing(text.codeUnitAt(at))) continue;
      if (at > from) _addSpaced(builder, text.substring(from, at), inside);
      builder
        ..pushStyle(_styles.cachedUnspacedStyle(inside.$1))
        ..addText(text[at])
        ..pop();
      from = at + 1;
    }
    if (from < text.length) _addSpaced(builder, text.substring(from), inside);
  }

  static bool _holdsUnspaced(String text) {
    for (var at = 0; at < text.length; at++) {
      if (_takesNoSpacing(text.codeUnitAt(at))) return true;
    }
    return false;
  }

  /// Whether [unit] is written with no letter spacing, as Chrome spaces
  /// none of them: a zero-width space, the word joiner written to keep text
  /// together, as after a slash, and the controls that order bidirectional
  /// text, which isolate an inline box such as a list item set inline.
  static bool _takesNoSpacing(int unit) =>
      unit == 0x200B ||
      unit == 0x2060 ||
      unit == 0x200E ||
      unit == 0x200F ||
      (unit >= 0x202A && unit <= 0x202E) ||
      (unit >= 0x2066 && unit <= 0x2069);

  /// Adds [text] to [builder] in the style [inside] names. Where that style
  /// has word spacing, each space and no-break space stands in a style of
  /// its own that carries the room as letter spacing: the text engine adds
  /// word spacing to a space only after a letter, never to the first of a
  /// line, one that ends its style or a no-break space, where Chrome adds
  /// it to every one.
  void _addSpaced(
    ui.ParagraphBuilder builder,
    String text,
    (ComputedStyle, bool)? inside,
  ) {
    final spaced = switch (inside) {
      (final style, final decorated) when style.wordSpacing != 0 => (
        style,
        decorated,
      ),
      _ => null,
    };
    if (spaced == null) {
      builder.addText(text);
      return;
    }
    final (style, decorated) = spaced;
    var from = 0;
    for (var at = 0; at < text.length; at++) {
      final unit = text.codeUnitAt(at);
      if (unit != 0x20 && unit != 0xA0) continue;
      if (at > from) builder.addText(text.substring(from, at));
      builder
        ..pushStyle(
          _styles.cachedSeparatorStyle(
            style,
            unit: unit,
            decorated: decorated,
          ),
        )
        ..addText(text[at])
        ..pop();
      from = at + 1;
    }
    if (from < text.length) builder.addText(text.substring(from));
  }
}

/// A stretch of a paragraph: text in one shape, which a native paragraph
/// shapes in one go, or a spacer of a fixed width.
final class StyledRun {
  const StyledRun.text(ComputedStyle this.style, this.text, this.reach)
    : spacer = null,
      hangs = false;

  const StyledRun.spacer(double this.spacer, this.reach, {this.hangs = false})
    : style = null,
      text = '';

  /// The style of the text, `null` for a spacer.
  final ComputedStyle? style;
  final String text;

  /// The width of a spacer, `null` for text.
  final double? spacer;

  /// Whether the spacer is the end of a box after a space, which a line may
  /// end after and which hangs with the space at the end of a line.
  final bool hangs;

  /// How far the inline boxes the run is in reach above and below the
  /// baseline, the root box's included: what the run gives its line. In
  /// quirks mode only the box the text is in counts, and a spacer gives
  /// nothing.
  final BoxExtent? reach;
}

/// The glyphs of [text], set upright from [start] to [end] in a paragraph
/// in [style], each [advance] down the line, or all of them [combined]
/// across in the room of one.
final class UprightStretch {
  const UprightStretch(
    this.start,
    this.end,
    this.style,
    this.advance,
    this.text, {
    this.combined = false,
  });

  final bool combined;

  final int start;
  final int end;
  final ComputedStyle style;
  final double advance;
  final String text;
}

/// Where the tab stops are for a tab: [stop] apart, and a tab never takes
/// less than half a [space].
final class TabStops {
  const TabStops(this.stop, this.space);

  final double stop;
  final double space;

  /// The width of a tab that starts [across] its line: as far as the next
  /// stop, but a whole stop more when that is less than half a space, as
  /// Chrome has it.
  double reach(double across) {
    if (stop <= 0) return 0;
    final width = stop - across % stop;
    if (width < space / 2 || width < _slack) return width + stop;
    return width;
  }

  /// The width a tab that starts at a stop does not take.
  static const double _slack = 0.001;
}

final class _Tab {
  _Tab(this.op, this.at, this.stops, this.width);

  /// The operation that writes it, its offset in the text, and its stops.
  final int op;
  final int at;
  final TabStops stops;
  double width;
}

/// A tab's room written as a space of [style] that advances [width], or an
/// [edge]'s, [glued] to the text beside it as a no-break space or hanging
/// after a space as one.
/// Text written in one style, from offset [start], with the letter spacing
/// the text engine draws its glyphs with and its separators with.
final class _SpacedText {
  const _SpacedText(this.start, this.text, this.spacing, this.separatorSpacing);

  final int start;
  final String text;
  final double spacing;
  final double separatorSpacing;

  int get end => start + text.length;
}

final class _Room {
  const _Room(this.style, this.width, this.glued, {this.edge = false});

  final ComputedStyle style;
  final double width;
  final bool glued;
  final bool edge;
}

final class _Placeholder {
  const _Placeholder(
    this.width,
    this.height,
    this.baselineOffset,
    this.align, {
    required this.spacer,
    this.raises = false,
  });

  final double width;
  final double height;
  final double baselineOffset;
  final LineAlign align;
  final bool spacer;

  /// Whether the spacer is as tall as its [height] on the line, as a list
  /// marker's room is, rather than flat.
  final bool raises;

  bool sameAs(_Placeholder other) =>
      width == other.width &&
      height == other.height &&
      align == other.align &&
      baselineOffset == other.baselineOffset &&
      raises == other.raises;
}

/// Fades the text of inline boxes with `opacity` while a paragraph is
/// built: each style opened in one is followed by a style that draws its
/// colors at the product of the opacities around it.
final class _TextFader {
  _TextFader(this._styles);

  final TextStyleBuilder _styles;
  final List<double> _alphas = [];
  final List<ComputedStyle?> _colors = [];
  final List<bool> _overlaid = [];

  void opened(ui.ParagraphBuilder builder, int op, Object arg) {
    final outer = switch (_alphas.isEmpty) {
      true => 1.0,
      false => _alphas.last,
    };
    final style = switch (arg) {
      final ComputedStyle own => own,
      final _Room room => room.style,
      _ => null,
    };
    final colors = switch ((style, _colors.isEmpty)) {
      (final ComputedStyle own, _) => own,
      (null, true) => null,
      (null, false) => _colors.last,
    };
    final boxOpens =
        op == ParagraphScript._push || op == ParagraphScript._pushPlain;
    final own = switch (style) {
      final ComputedStyle box
          when boxOpens && box.opacity < 1 && box.display == Kw.inline =>
        box.opacity,
      _ => 1.0,
    };
    final alpha = outer * own;
    final overlaid = alpha < 1 && colors != null;
    if (overlaid) builder.pushStyle(_styles.fadedStyle(colors, alpha));
    _alphas.add(alpha);
    _colors.add(colors);
    _overlaid.add(overlaid);
  }

  void closing(ui.ParagraphBuilder builder) {
    if (_alphas.isEmpty) return;
    _alphas.removeLast();
    _colors.removeLast();
    if (_overlaid.removeLast()) builder.pop();
  }
}

/// Builds a paragraph for one shadow pass: after every style pushed, a style
/// with the shadow color of the innermost box goes over it, so the text and
/// its decorations draw in that color, or not at all.
final class _ShadowTint implements ui.ParagraphBuilder {
  _ShadowTint(this._inner, this._styles, this._pass, ComputedStyle block) {
    _boxes.add(block);
    _alphas.add(1);
    _tints.add(_styles.shadowTint(block, _pass, 1));
    _inner.pushStyle(_tints.last);
  }

  final ui.ParagraphBuilder _inner;
  final TextStyleBuilder _styles;
  final TextShadowPass _pass;
  final List<ComputedStyle> _boxes = [];
  final List<double> _alphas = [];
  final List<ui.TextStyle> _tints = [];

  /// The push [op] with [arg] is about to open: what follows takes the
  /// shadow color of its style, faded as an inline box with opacity fades
  /// its text.
  void enter(int op, Object arg) {
    final style = switch (arg) {
      final ComputedStyle own => own,
      _Room(:final style) => style,
      _ => _boxes.last,
    };
    final boxOpens =
        op == ParagraphScript._push || op == ParagraphScript._pushPlain;
    final own = switch (boxOpens &&
        style.opacity < 1 &&
        style.display == Kw.inline) {
      true => style.opacity,
      false => 1.0,
    };
    final alpha = _alphas.last * own;
    _boxes.add(style);
    _alphas.add(alpha);
    _tints.add(_styles.shadowTint(style, _pass, alpha));
  }

  /// The box [enter] opened has closed.
  void leave() {
    if (_boxes.length < 2) return;
    _boxes.removeLast();
    _alphas.removeLast();
    _tints.removeLast();
  }

  @override
  int get placeholderCount => _inner.placeholderCount;

  @override
  List<double> get placeholderScales => _inner.placeholderScales;

  @override
  void pushStyle(ui.TextStyle style) {
    _inner
      ..pushStyle(style)
      ..pushStyle(_tints.last);
  }

  @override
  void pop() {
    _inner
      ..pop()
      ..pop();
  }

  @override
  void addText(String text) => _inner.addText(text);

  @override
  void addPlaceholder(
    double width,
    double height,
    ui.PlaceholderAlignment alignment, {
    double scale = 1.0,
    double? baselineOffset,
    ui.TextBaseline? baseline,
  }) => _inner.addPlaceholder(
    width,
    height,
    alignment,
    scale: scale,
    baselineOffset: baselineOffset,
    baseline: baseline,
  );

  @override
  ui.Paragraph build() => _inner.build();
}
