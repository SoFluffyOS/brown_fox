import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/block_content_alignment.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/indented_widths.dart';
import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/line_indents.dart';
import 'package:fluffy_render/src/layout/list_marker.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/replaced.dart';
import 'package:fluffy_render/src/layout/soft_hyphens.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// Content-based widths: the narrowest a box can be without overflowing
/// (`min-content`) and the width it would take with no wrapping
/// (`max-content`). Both are border-box widths without margins, computed at
/// most once per layout pass.
final class IntrinsicSizer {
  IntrinsicSizer(this.engine);

  final LayoutEngine engine;

  /// The width a paragraph is laid out at to read its intrinsic widths.
  static const double unbounded = 100000;

  /// The min-content width of [paragraph], laid out unbounded. A paragraph
  /// with break points inside its words is laid out as narrow as it goes
  /// first, as its width unwrapped ignores them; the pieces it then breaks
  /// into give the width, where a line may carry the space that follows a
  /// piece.
  static double leastWidth(
    ui.Paragraph paragraph, {
    required bool inWords,
    required String text,
    String? spaced,
  }) {
    if (spaced != null) {
      return LayoutUnit.ceil(widestPiece(paragraph, spaced));
    }
    if (inWords) {
      paragraph.layout(const ui.ParagraphConstraints(width: 1));
      return LayoutUnit.ceil(paragraph.minIntrinsicWidth);
    }
    return LayoutUnit.ceil(narrowestOf(paragraph, text));
  }

  /// The min-content width of [paragraph], laid out unbounded and built
  /// from [text] when given. The text engine reports the whole line for
  /// text without a space, though it breaks Chinese, Japanese and Korean
  /// between their letters, so such text is measured by the pieces it
  /// breaks into there.
  static double narrowestOf(ui.Paragraph paragraph, [String? text]) {
    final least = paragraph.minIntrinsicWidth;
    if (text == null) return least;
    final letters = _breaksOnlyBetweenLetters(text);
    if (!letters && !_breaksOnlyAtMarks(text)) return least;
    var widest = 0.0;
    var start = 0;
    for (var at = 0; at < text.length; at++) {
      final last = at + 1 == text.length;
      final breaksAfter =
          last ||
          switch (letters) {
            true =>
              _isLetterBreaking(text.codeUnitAt(at)) &&
                  _isLetterBreaking(text.codeUnitAt(at + 1)),
            false => _breaksAtMark(text, at),
          };
      if (!breaksAfter) continue;
      final boxes = paragraph.getBoxesForRange(start, at + 1);
      if (boxes.isNotEmpty) {
        final left = boxes.map((box) => box.left).reduce(math.min);
        final right = boxes.map((box) => box.right).reduce(math.max);
        widest = math.max(widest, right - left);
      }
      start = at + 1;
    }
    if (widest == 0) return least;
    return math.min(least, widest);
  }

  /// Whether [text] has no space to break at but a zero-width space, as
  /// between the brackets of `[21][31]`, or a hyphen between words, as in
  /// `self-contained`: the text engine reports the whole line as its
  /// narrowest.
  static bool _breaksOnlyAtMarks(String text) {
    var marks = false;
    for (var at = 0; at < text.length; at++) {
      switch (text.codeUnitAt(at)) {
        case 0x09 || 0x0A || 0x20 || 0xFFFC:
          return false;
      }
      if (!marks && at + 1 < text.length) marks = _breaksAtMark(text, at);
    }
    return marks;
  }

  /// Whether a line may break after offset [at] of [text]: after a
  /// zero-width space, a hyphen between a letter or digit and a letter, or a
  /// question mark before a letter, a digit or what opens a query's next
  /// part, as in `page?id=12` (an exclamation mark holds, as in Chrome).
  static bool _breaksAtMark(String text, int at) {
    final unit = text.codeUnitAt(at);
    // A soft hyphen, which the text engine breaks at too.
    if (unit == 0x200B || unit == SoftHyphens.softHyphen) return true;
    if (unit == 0x3F && at + 1 < text.length) {
      final next = text.codeUnitAt(at + 1);
      return _isAsciiWord(next) ||
          switch (next) {
            0x3D || 0x28 || 0x5B || 0x7B || 0x5F || 0x26 || 0x23 => true,
            _ => false,
          };
    }
    if (unit != 0x2D || at == 0 || at + 1 >= text.length) return false;
    return _isAsciiWord(text.codeUnitAt(at - 1)) &&
        _isAsciiLetter(text.codeUnitAt(at + 1));
  }

  static bool _isAsciiLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static bool _isAsciiWord(int unit) =>
      _isAsciiLetter(unit) || (unit >= 0x30 && unit <= 0x39);

  /// Whether [text] has no space or joiner to break or hold at, but letters
  /// of a script that breaks between them.
  static bool _breaksOnlyBetweenLetters(String text) {
    var between = false;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      switch (unit) {
        case 0x09 || 0x0A || 0x20 || 0x200B || 0x2060 || 0xFFFC:
          return false;
      }
      if (_isLetterBreaking(unit)) between = true;
    }
    return between;
  }

  /// Whether a line may break between [unit] and another such letter:
  /// ideographs, kana and Hangul syllables.
  static bool _isLetterBreaking(int unit) => switch (unit) {
    (>= 0x3041 && < 0x3097) ||
    (>= 0x30A1 && < 0x30FB) ||
    (>= 0x3400 && < 0x4DC0) ||
    (>= 0x4E00 && < 0xA000) ||
    (>= 0xAC00 && < 0xD7A4) ||
    (>= 0xF900 && < 0xFB00) => true,
    _ => false,
  };

  /// The width of the widest stretch of [paragraph], built from [text],
  /// that the text engine breaks and Chrome keeps whole, or 0. The text
  /// engine breaks before and after every box, where a no-break space allows
  /// no break before the box after it, and an inline element set in a box
  /// of its own to be raised or aligned ([inlineBoxes], its offsets) is
  /// text to Chrome, which does not break where it touches other text.
  static double widestGluedBox(
    ui.Paragraph paragraph,
    String text,
    Set<int> inlineBoxes,
  ) {
    final widths = <int, double>{};
    double widthOf(int at) => widths[at] ??= paragraph
        .getBoxesForRange(at, at + 1)
        .fold(0.0, (sum, box) => sum + box.right - box.left);
    // A box the text engine breaks around, unless it is empty.
    bool isBox(int at) =>
        text.codeUnitAt(at) == 0xFFFC &&
        !inlineBoxes.contains(at) &&
        widthOf(at) > 0;
    bool breaksBetween(int before) {
      final unit = text.codeUnitAt(before);
      final next = text.codeUnitAt(before + 1);
      if (_breaksAfter(unit) || _isSpace(next)) return true;
      if (isBox(before)) return true;
      // Two inline boxes glued together have a word joiner between them.
      final twoBoxes =
          inlineBoxes.contains(before) && inlineBoxes.contains(before + 1);
      if (twoBoxes) return true;
      if (isBox(before + 1)) return !_glues(unit);
      return false;
    }

    bool joins(int before) {
      if (breaksBetween(before)) return false;
      final unit = text.codeUnitAt(before);
      final next = text.codeUnitAt(before + 1);
      final boxAfterSpace = next == 0xFFFC && _glues(unit);
      final touchesInlineBox =
          inlineBoxes.contains(before) || inlineBoxes.contains(before + 1);
      return boxAfterSpace || touchesInlineBox;
    }

    var widest = 0.0;
    var reached = -1;
    for (var before = 0; before + 1 < text.length; before++) {
      if (before < reached || !joins(before)) continue;
      var start = before;
      while (start > 0 && !breaksBetween(start - 1)) {
        start--;
      }
      var end = before + 1;
      while (end + 1 < text.length && !breaksBetween(end)) {
        end++;
      }
      reached = end;
      final boxes = paragraph.getBoxesForRange(start, end + 1);
      if (boxes.isEmpty) continue;
      final left = boxes.map((box) => box.left).reduce(math.min);
      final right = boxes.map((box) => box.right).reduce(math.max);
      widest = math.max(widest, right - left);
    }
    return widest;
  }

  /// No-break space, narrow no-break space, word joiner and zero-width
  /// no-break space: no line breaks after them.
  static bool _glues(int unit) =>
      unit == 0xA0 || unit == 0x202F || unit == 0x2060 || unit == 0xFEFF;

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x200B || unit == 0x0A || unit == 0x09;

  /// Whether a line may break after [unit] whatever follows: after a
  /// space, a hyphen, a dash, a slash, a question or exclamation mark, or
  /// in text that breaks between its characters.
  static bool _breaksAfter(int unit) =>
      _isSpace(unit) ||
      unit == 0x2D ||
      unit == 0x2F ||
      unit == 0x3F ||
      unit == 0x21 ||
      unit == 0x2010 ||
      unit == 0x2013 ||
      unit == 0x2014 ||
      (unit >= 0x2E80 && unit <= 0x9FFF) ||
      (unit >= 0xF900 && unit <= 0xFAFF) ||
      (unit >= 0xFF00 && unit <= 0xFFEF);

  /// The width of the widest stretch of [text], laid out in [paragraph]
  /// unwrapped, that has no break point inside, a space or a line break
  /// ending the stretch it follows. A space of `break-spaces` text never
  /// hangs and a line may break after each, so the narrowest line holds a
  /// word and the one space after it; the text engine's own widest word
  /// leaves the space out, and in the layout's text, where the no-break space
  /// of each space is followed by a zero-width space that is the break
  /// point, it is the whole text.
  static double widestPiece(ui.Paragraph paragraph, String text) {
    var widest = 0.0;
    var start = 0;
    for (var at = 0; at < text.length; at++) {
      final unit = text.codeUnitAt(at);
      final breaksAfter = unit == 0x200B || unit == 0x20 || unit == 0x0A;
      if (!breaksAfter && at + 1 < text.length) continue;
      final boxes = paragraph.getBoxesForRange(start, at + 1);
      if (boxes.isNotEmpty) {
        final left = boxes.map((box) => box.left).reduce(math.min);
        final right = boxes.map((box) => box.right).reduce(math.max);
        widest = math.max(widest, right - left);
      }
      start = at + 1;
    }
    return widest;
  }

  /// Intrinsic widths worked out rather than read from the lanes, for tests
  /// and profiling.
  int measured = 0;

  double maxContent(int node) {
    _measure(node);
    return engine.store.maxContent[node];
  }

  double minContent(int node) {
    _measure(node);
    return engine.store.minContent[node];
  }

  /// Min-content width of [node] from its content alone, ignoring a specified
  /// `width`: the content-based minimum size of a flex item.
  double contentMinContent(int node) {
    final store = engine.store;
    store.ensure(node + 1);
    final fresh = engine.isMeasureFresh(
      node,
      store.contentMinStamp,
      store.contentMinCleanEpoch,
    );
    if (fresh) return store.contentMin[node];
    measured++;
    final width = _contentMinContent(node);
    store.contentMin[node] = width;
    return width;
  }

  /// The content size suggestion of the flex item [node]: its min-content
  /// width from its content alone, except that a picture whose width or
  /// max-width is a percentage counts its natural width, which it gives up
  /// only as a contribution to the box around it, as Chrome sizes it.
  double contentSizeSuggestion(int node) {
    final style = engine.style(node);
    final replaced = engine.measureReplaced(node, style);
    if (replaced == null) return contentMinContent(node);
    final compressed =
        _isCompressible(node, style) &&
        !_showsAlt(node) &&
        _fallbackWidths(node, style) == null &&
        !fillsContainer(node, style);
    if (!compressed) return contentMinContent(node);
    final extra = BoxMetrics(style, 0, engine.units).extraWidth;
    return _naturalWidth(style, replaced, style.sizesBorderBox) + extra;
  }

  /// The min-content and max-content widths of what [node] holds, without
  /// its own box.
  (double, double) contentWidths(int node) =>
      _content(node, engine.style(node));

  /// The content width a replaced box with a ratio takes from a definite
  /// `height` of its own, or `null` without one.
  double? _widthFromOwnHeight(
    ComputedStyle style,
    ReplacedBox replaced,
    bool borderBox,
  ) {
    final definite =
        style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) == 0;
    if (!definite || !replaced.ratio || replaced.height <= 0) return null;
    final height = switch (borderBox) {
      true =>
        style.pxOf(Prop.height) -
            BoxMetrics(style, 0, engine.units).extraHeight,
      false => style.pxOf(Prop.height),
    };
    final (minimum, maximum) = _heightLimits(style, borderBox);
    final kept = math.max(math.min(height, maximum), minimum);
    return math.max(0.0, kept) * replaced.width / replaced.height;
  }

  /// The content width of a replaced box of auto width and height: its
  /// natural width, kept within the widths its min-height and max-height
  /// give it through its ratio.
  double _naturalWidth(
    ComputedStyle style,
    ReplacedBox replaced,
    bool borderBox,
  ) {
    if (!replaced.ratio || replaced.height <= 0) return replaced.width;
    final (minimum, maximum) = _heightLimits(style, borderBox);
    final perHeight = replaced.width / replaced.height;
    // Without a max-height nothing caps the width: a picture 0 wide would
    // otherwise take infinity times 0, which is no number.
    final capped = switch (maximum.isFinite) {
      true => math.min(replaced.width, maximum * perHeight),
      false => replaced.width,
    };
    final kept = math.max(capped, minimum * perHeight);
    return math.max(0.0, kept);
  }

  /// The content heights the min-height and max-height of [style] keep a
  /// box between, where they are lengths that need no containing block.
  (double, double) _heightLimits(ComputedStyle style, bool borderBox) {
    double? limit(int prop) {
      final fixed =
          style.kindOf(prop) == ValueKind.length && style.percentOf(prop) == 0;
      if (!fixed) return null;
      return switch (borderBox) {
        true =>
          style.pxOf(prop) - BoxMetrics(style, 0, engine.units).extraHeight,
        false => style.pxOf(prop),
      };
    }

    return (
      limit(Prop.minHeight) ?? 0,
      limit(Prop.maxHeight) ?? double.infinity,
    );
  }

  double _contentMinContent(int node) {
    final style = engine.style(node);
    if (style.isDisplayNone) return 0;
    if (engine.writing.inUse && engine.writing.isRoot(node)) {
      return minContent(node);
    }
    final replaced = engine.measureReplaced(node, style);
    final extra = BoxMetrics(style, 0, engine.units).extraWidth;
    if (replaced != null) {
      if (_fallbackWidths(node, style) case (final least, _)) {
        return least + extra;
      }
      final follows =
          (_isCompressible(node, style) && !_showsAlt(node)) ||
          fillsContainer(node, style);
      if (follows) return extra;
      return _naturalWidth(style, replaced, style.sizesBorderBox) + extra;
    }
    final borderBox = style.sizesBorderBox;
    final hasDefiniteWidth =
        style.kindOf(Prop.width) == ValueKind.length &&
        style.percentOf(Prop.width) == 0;
    final transferred = switch (hasDefiniteWidth) {
      true => null,
      false => _widthFromHeight(
        style,
        BoxMetrics(style, 0, engine.units),
        extra,
        borderBox,
      ),
    };
    if (transferred != null) {
      return math.max(transferred, _ratioMinimum(node, style, extra));
    }
    return _content(node, style).$1 + extra;
  }

  /// The automatic minimum width of a box whose width an `aspect-ratio`
  /// gives: its content at its narrowest, unless it has a `min-width` of
  /// its own or clips its content, as Chrome sizes it; else 0.
  double _ratioMinimum(int node, ComputedStyle style, double extra) {
    if (style.kindOf(Prop.minWidth) != ValueKind.auto) return 0;
    final clips = switch (style.keywordOf(Prop.overflowX)) {
      Kw.visible || Kw.clip => false,
      _ => true,
    };
    if (clips) return 0;
    return _content(node, style).$1 + extra;
  }

  void _measure(int node) {
    final store = engine.store;
    store.ensure(node + 1);
    // Nothing below changed since the widths were measured, so they hold
    // for this pass too.
    final fresh = engine.isMeasureFresh(
      node,
      store.intrinsicStamp,
      store.intrinsicCleanEpoch,
    );
    if (fresh) {
      return;
    }
    measured++;
    final style = engine.style(node);
    if (style.isDisplayNone) {
      store.minContent[node] = 0;
      store.maxContent[node] = 0;
      return;
    }
    // A row measured alone is the anonymous cell around what it holds,
    // which takes no width, padding or border of the row's.
    if (style.display == Kw.tableRow) {
      final (least, most) = _flowContent(node);
      store.minContent[node] = least;
      store.maxContent[node] = most;
      return;
    }
    final metrics = BoxMetrics(style, 0, engine.units);
    final extra = metrics.extraWidth;
    final borderBox = style.sizesBorderBox;
    // The root of an orthogonal flow is as wide as its turned lines stack,
    // which only laying it out tells.
    if (engine.writing.inUse && engine.writing.isRoot(node)) {
      engine.block.layout(node, engine.viewportWidth, shrinkToFit: true);
      final width = engine.width(node);
      store.minContent[node] = width;
      store.maxContent[node] = width;
      return;
    }

    final replaced = engine.measureReplaced(node, style);
    var minimum = 0.0;
    var maximum = 0.0;
    final hasDefiniteWidth =
        style.kindOf(Prop.width) == ValueKind.length &&
        style.percentOf(Prop.width) == 0;
    if (hasDefiniteWidth) {
      final specified = style.pxOf(Prop.width);
      minimum = switch (borderBox) {
        true => specified,
        false => specified + extra,
      };
      maximum = minimum;
      // A table is never narrower than its columns need, whatever its width.
      final display = style.display;
      final isTable =
          (display == Kw.table || display == Kw.inlineTable) &&
          engine.table.holdsParts(node);
      if (isTable) {
        final least = engine.table.intrinsic(node).$1 + extra;
        minimum = math.max(minimum, least);
        maximum = math.max(maximum, least);
      }
    }
    final fallback = switch (!hasDefiniteWidth && replaced != null) {
      true => _fallbackWidths(node, style),
      false => null,
    };
    if (fallback != null) {
      minimum = fallback.$1 + extra;
      maximum = fallback.$2 + extra;
    } else if (!hasDefiniteWidth && replaced != null) {
      // A width attribute is a width of its own, as a presentational hint,
      // which a height, min-height or max-height does not reach through the
      // ratio, as in Chrome.
      final widthGiven = engine.block.hintsSize(node, Atoms.width, style);
      final natural = switch (widthGiven) {
        true => replaced.width,
        false => _naturalWidth(style, replaced, borderBox),
      };
      minimum = natural + extra;
      maximum = minimum;
      // Its width follows the container, so it can shrink to nothing; an
      // svg that fills its container asks for nothing either, as in Chrome.
      if (_isCompressible(node, style) && !_showsAlt(node)) minimum = extra;
      if (fillsContainer(node, style)) {
        minimum = extra;
        maximum = extra;
      }
      // A height of its own gives the width through the picture's shape,
      // as for a logo sized by `height` alone in a flex row.
      final fromHeight = switch (widthGiven) {
        true => null,
        false => _widthFromOwnHeight(style, replaced, borderBox),
      };
      if (fromHeight case final width?) {
        maximum = width + extra;
        if (!_isCompressible(node, style)) minimum = maximum;
      }
    }
    final transferred = switch (hasDefiniteWidth || replaced != null) {
      true => null,
      false => _widthFromHeight(style, metrics, extra, borderBox),
    };
    if (transferred != null) {
      final width = math.max(transferred, _ratioMinimum(node, style, extra));
      minimum = width;
      maximum = width;
    }
    if (!hasDefiniteWidth && replaced == null && transferred == null) {
      final content = _content(node, style);
      minimum = content.$1 + extra;
      maximum = content.$2 + extra;
      // The content-based minimum of a box without a width is the same
      // number before clamping, so a flex item does not measure it again.
      store.contentMin[node] = minimum;
      store.contentMinStamp[node] = engine.pass + 1;
      store.contentMinCleanEpoch[node] = store.epoch;
      // A width of min-content or max-content is that width of the content
      // whatever room there is, so it is all the box contributes either way.
      if (style.kindOf(Prop.width) == ValueKind.keyword) {
        (minimum, maximum) = switch (style.keywordOf(Prop.width)) {
          Kw.minContent => (minimum, minimum),
          Kw.maxContent => (maximum, maximum),
          _ => (minimum, maximum),
        };
      }
    }
    (minimum, maximum) = _clamp(
      node,
      style,
      minimum,
      maximum,
      extra,
      borderBox,
      sizesByContent: replaced == null,
    );
    store.minContent[node] = math.max(minimum, extra);
    store.maxContent[node] = math.max(maximum, extra);
  }

  /// The min-content and max-content widths of the fallback a picture that
  /// did not load shows out of a line, its icon and its `alt` text, when it
  /// is given no width and not both its sizes: Chrome sizes that block by what it holds,
  /// not by a size one attribute and a square would give (ghpricing's
  /// testimonial logos, 92px wide where Chrome has 32px); `null` for any
  /// other box.
  (double, double)? _fallbackWidths(int node, ComputedStyle style) {
    if (!engine.isBrokenBlockPicture(node, style)) return null;
    // A width attribute is the block's width.
    final sized = engine.sizedBy(node);
    if (BrokenAlt.givesSize(engine.arena, sized, Atoms.width, style: style)) {
      return null;
    }
    final alt = BrokenAlt.textOf(engine, node);
    if (alt.isEmpty) {
      // Without an alt attribute it holds the icon, which a height
      // attribute alone does not widen; an empty alt holds nothing.
      final arena = engine.arena;
      final iconOnly =
          !arena.hasAttribute(node, arena.atoms.intern('alt')) &&
          style.isAuto(Prop.width);
      return switch (iconOnly) {
        true => (BrokenAlt.iconSize, BrokenAlt.iconSize),
        false => null,
      };
    }
    return BrokenAlt.widthsOf(engine, alt, style, engine.arena.styleId[node]);
  }

  /// Whether [node] is a picture that did not load and shows its `alt`
  /// text: Chrome lays it out as a box of text, not as a replaced element,
  /// so a percentage width or max-width does not let it shrink to nothing.
  bool _showsAlt(int node) {
    final arena = engine.arena;
    if (arena.tagAtom[node] != Atoms.img) return false;
    if (!engine.replaced.isBroken(node)) return false;
    if (BrokenAlt.textOf(engine, node).isEmpty) return false;
    // One the page made an inline block keeps the box its sizes give.
    final style = engine.style(node);
    final keepsBox =
        style.display == Kw.inlineBlock &&
        style.numberOf(Prop.replacedInline) != 1 &&
        BrokenAlt.isSized(engine, node, style);
    return !keepsBox;
  }

  /// Whether the replaced element [node] can shrink to nothing in a
  /// min-content size: its width is a percentage, or its maximum width is
  /// and it shows a picture; a picture that failed to load keeps the width
  /// its attributes give under a percentage max-width, as Chrome measures
  /// it (openprops' gallery: a missing 1600px card with `max-width: 100%`
  /// asks for 1600px).
  bool _isCompressible(int node, ComputedStyle style) {
    final widthIsPercent =
        style.kindOf(Prop.width) == ValueKind.length &&
        style.percentOf(Prop.width) != 0;
    final maxIsPercent =
        style.kindOf(Prop.maxWidth) == ValueKind.length &&
        style.percentOf(Prop.maxWidth) != 0;
    final failed =
        engine.arena.tagAtom[node] == Atoms.img &&
        engine.replaced.isBroken(node);
    return widthIsPercent || (maxIsPercent && !failed);
  }

  /// The border-box width a set height and an `aspect-ratio` give, or `null`
  /// when either is missing.
  double? _widthFromHeight(
    ComputedStyle style,
    BoxMetrics metrics,
    double extraWidth,
    bool borderBox,
  ) {
    final hasDefiniteHeight =
        style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) == 0;
    if (!hasDefiniteHeight) return null;
    final ratio = engine.block.aspectRatio(style);
    if (ratio == null) return null;
    // The ratio is that of the box `box-sizing` names, unless `auto` makes
    // it the content box's: the border box's own, or the content box's
    // with the padding and borders added.
    final specified = math.max(0.0, style.pxOf(Prop.height));
    final contentHeight = switch (borderBox) {
      true => math.max(0.0, specified - metrics.extraHeight),
      false => specified,
    };
    return switch (engine.block.ratioSizesBorderBox(style)) {
      true => specified * ratio,
      false => contentHeight * ratio + extraWidth,
    };
  }

  /// [minimum] and [maximum] kept within the min-width and max-width of
  /// [style]: lengths that need no containing block, and, for a box sized
  /// by its content ([sizesByContent]), min-content and max-content, which
  /// stand for those widths of the content and the padding and border
  /// around it, whatever the box-sizing, as the box's own layout has them.
  (double, double) _clamp(
    int node,
    ComputedStyle style,
    double minimum,
    double maximum,
    double extra,
    bool borderBox, {
    required bool sizesByContent,
  }) {
    var low = minimum;
    var high = maximum;
    (double, double)? content;
    double? limitOf(int prop) {
      final kind = style.kindOf(prop);
      if (kind == ValueKind.length) {
        if (style.percentOf(prop) != 0) return null;
        return switch (borderBox) {
          true => style.pxOf(prop),
          false => style.pxOf(prop) + extra,
        };
      }
      if (!sizesByContent || kind != ValueKind.keyword) return null;
      final keyword = style.keywordOf(prop);
      if (keyword != Kw.minContent && keyword != Kw.maxContent) return null;
      final (least, most) = content ??= _content(node, style);
      return switch (keyword) {
        Kw.minContent => least + extra,
        _ => most + extra,
      };
    }

    if (limitOf(Prop.maxWidth) case final limit?) {
      low = math.min(low, limit);
      high = math.min(high, limit);
    }
    if (limitOf(Prop.minWidth) case final limit?) {
      low = math.max(low, limit);
      high = math.max(high, limit);
    }
    return (low, high);
  }

  (double, double) _content(int node, ComputedStyle style) {
    // A container's inline size cannot depend on what it holds.
    final containerType = style.keywordOf(Prop.containerType);
    if (containerType == Kw.inlineSize || containerType == Kw.size) {
      return (0, 0);
    }
    if (engine.containsSize(style, inline: true)) {
      final width = LayoutEngine.intrinsicSizeOf(
        style,
        Prop.containIntrinsicWidth,
      );
      return (width, width);
    }
    final display = style.display;
    if (display == Kw.flex || display == Kw.inlineFlex) {
      return _withLegend(node, engine.flex.intrinsic(node));
    }
    if (display == Kw.grid || display == Kw.inlineGrid) {
      return _withLegend(node, engine.grid.intrinsic(node));
    }
    final isTable = display == Kw.table || display == Kw.inlineTable;
    if (isTable && engine.table.holdsParts(node)) {
      return engine.table.intrinsic(node);
    }
    return _flowContent(node);
  }

  /// [items], the widths of the items of the flex or grid container [node],
  /// widened to the legend it shows in its border when it is a fieldset.
  (double, double) _withLegend(int node, (double, double) items) {
    final legend = engine.borderLegend(node);
    if (legend == DocumentArena.noNode) return items;
    final margins = BoxMetrics(engine.style(legend), 0, engine.units);
    return (
      math.max(items.$1, minContent(legend) + margins.marginWidth),
      math.max(items.$2, maxContent(legend) + margins.marginWidth),
    );
  }

  (double, double) _flowContent(int node) {
    var firstRun = true;
    var minimum = 0.0;
    var maximum = 0.0;
    var floatRun = 0.0;
    // The widest line of the inline content since the last block child:
    // floats in the same inline formatting context share its lines.
    var lineRun = 0.0;
    final children = engine.flowChildren(node, split: true);
    var index = 0;
    // The first child past the out-of-flow boxes last looked past.
    var flowAt = -1;
    while (index < children.length) {
      final child = children[index];
      final kind = engine.classify(child);
      if (kind == FlowKind.outOfFlow && index > flowAt) {
        flowAt = engine.pastOutOfFlow(children, index);
      }
      final startsRun =
          kind == FlowKind.outOfFlow &&
          flowAt < children.length &&
          engine.classify(children[flowAt]) == FlowKind.inline;
      if (kind == FlowKind.skip || (kind == FlowKind.outOfFlow && !startsRun)) {
        index++;
        continue;
      }
      if (engine.table.isLoosePart(child)) {
        // Rows and cells side by side stand in one anonymous table.
        final parts = <int>[];
        while (index < children.length) {
          final next = children[index];
          if (engine.table.isLoosePart(next)) {
            parts.add(next);
            index++;
            continue;
          }
          final between =
              engine.classify(next) == FlowKind.skip ||
              engine.isCollapsibleBlank(next);
          if (!between) break;
          index++;
        }
        final (tableMin, tableMax) = engine.table.looseIntrinsic(node, parts);
        firstRun = false;
        floatRun = 0;
        lineRun = 0;
        minimum = math.max(minimum, tableMin);
        maximum = math.max(maximum, tableMax);
        continue;
      }
      if (kind == FlowKind.block || kind == FlowKind.floated) {
        if (kind == FlowKind.block) firstRun = false;
        final metrics = BoxMetrics(engine.style(child), 0, engine.units);
        minimum = math.max(minimum, minContent(child) + metrics.marginWidth);
        final width = maxContent(child) + metrics.marginWidth;
        // Floats sit side by side, so their widths add up, and a block
        // that starts a formatting context of its own stands beside them,
        // as Chrome sizes it; a plain block lets them overlap it.
        switch ((kind == FlowKind.floated, _formsContext(child))) {
          case (true, _):
            floatRun += width;
            maximum = math.max(maximum, floatRun + lineRun);
          case (false, true):
            lineRun = 0;
            maximum = math.max(maximum, floatRun + width);
          case (false, false):
            floatRun = 0;
            lineRun = 0;
            maximum = math.max(maximum, width);
        }
        index++;
        continue;
      }
      final items = <int>[];
      var hasContent = false;
      while (index < children.length) {
        final next = children[index];
        final nextKind = engine.classify(next);
        if (nextKind == FlowKind.block || nextKind == FlowKind.floated) break;
        // Out-of-flow boxes are in the run as layout keeps them, so the
        // paragraph measured here is the one laid out.
        if (nextKind == FlowKind.outOfFlow) items.add(next);
        if (nextKind == FlowKind.inline) {
          items.add(next);
          if (!engine.isCollapsibleBlank(next)) hasContent = true;
        }
        index++;
      }
      // White space between floats does not break their row.
      if (!hasContent) continue;
      final (runMin, runMax) = _indented(
        node,
        items,
        runIntrinsic(node, items),
        firstRun: firstRun,
      );
      firstRun = false;
      minimum = math.max(minimum, runMin);
      lineRun = math.max(lineRun, runMax);
      maximum = math.max(maximum, floatRun + lineRun);
    }
    return (minimum, maximum);
  }

  /// Whether the replaced box [node], styled [style], has no natural width
  /// and takes the width there is: an `<svg>`, or the picture of one, with
  /// a viewBox and no size of its own, unless a `width` attribute gives the
  /// picture one.
  bool fillsContainer(int node, ComputedStyle style) {
    if (!engine.replaced.fillsContainer(engine.arena, node)) return false;
    return !BrokenAlt.givesSize(
      engine.arena,
      engine.sizedBy(node),
      Atoms.width,
      style: style,
    );
  }

  /// Whether the block [node] lays out in a formatting context of its own,
  /// as block layout tells the blocks it keeps clear of floats.
  bool _formsContext(int node) {
    final style = engine.style(node);
    final display = style.display;
    return style.isScrollContainer ||
        BlockContentAlignment.aligns(style) ||
        (display != Kw.block &&
            display != Kw.listItem &&
            display != Kw.inline) ||
        engine.measureReplaced(node, style) != null;
  }

  /// [plain], the widths of [items] in [block], with the lines moved as
  /// the block's `text-indent` moves them; its percentage counts as nothing
  /// while the width is not known.
  (double, double) _indented(
    int block,
    List<int> items,
    (double, double) plain, {
    required bool firstRun,
  }) {
    final style = engine.style(block);
    // An inside marker takes room at the start of the first line, as the
    // block lays it out, which its widths count as Chrome counts them.
    final markerRoom = switch (firstRun && style.display == Kw.listItem) {
      true => ListMarker.insideRoomOf(engine, block, style),
      false => 0.0,
    };
    if (style.lengthOf(Prop.textIndent, 0) == 0 && markerRoom == 0) {
      return plain;
    }
    final indents = LineIndents.of(
      style,
      0,
      firstRun: firstRun,
      markerRoom: markerRoom,
    );
    final moves =
        indents.first != 0 || indents.afterBreak != 0 || indents.shift != 0;
    if (!moves) return plain;
    return IndentedWidths.of(engine, block, items, indents, plain);
  }

  /// Min-content and max-content widths of a stretch of inline nodes in
  /// [block].
  (double, double) runIntrinsic(int block, List<int> items) {
    final (least, most) = _runWidths(block, items);
    if (!_atomicsNarrow) return (least, most);
    // An atomic box that can narrow adds its longest word to the narrowest
    // line, not its whole width: the minimum comes from a paragraph built
    // with the boxes at their min-content width.
    final builder = InlineBuilder(
      engine,
      blockNode: block,
      width: unbounded,
      mode: AtomicMode.measureLeast,
      items: items,
    )..addAll(items);
    final script = builder.finish();
    engine.measuredParagraphs++;
    final paragraph = script.build()
      ..layout(const ui.ParagraphConstraints(width: unbounded));
    final narrowest = math.max(
      leastWidth(
        paragraph,
        inWords: builder.breaksInsideWords,
        text: script.plainText,
        spaced: _spacedText(builder, script),
      ),
      math.max(
        _gluedBoxes(paragraph, script),
        SoftHyphens.widestPiece(script, paragraph),
      ),
    );
    paragraph.dispose();
    return (math.min(narrowest, least), most);
  }

  /// The text of [script] when its spaces are kept and the narrowest line
  /// holds the space after a word, as `break-spaces` text has it.
  static String? _spacedText(InlineBuilder builder, ParagraphScript script) =>
      switch (builder.measuresSpaces) {
        true => script.plainText,
        false => null,
      };

  /// [widestGluedBox] of [paragraph], built from [script], when it holds a
  /// box.
  static double _gluedBoxes(ui.Paragraph paragraph, ParagraphScript script) {
    if (!script.hasPlaceholders) return 0;
    return LayoutUnit.ceil(
      widestGluedBox(paragraph, script.plainText, script.inlineBoxes),
    );
  }

  /// Whether the run last measured held an atomic box that can narrow, and
  /// has no line breaks forbidden.
  var _atomicsNarrow = false;

  /// The max-content width of [items] in [block] with their words shaped
  /// whole: the breaks min-content adds inside them cut Arabic letters
  /// from the ones they join and kerned pairs apart.
  double _wholeWordsWidth(int block, List<int> items) {
    final builder = InlineBuilder(
      engine,
      blockNode: block,
      width: unbounded,
      mode: AtomicMode.measure,
      minimumBreaks: false,
      items: items,
    )..addAll(items);
    final script = builder.finish();
    final paragraph = script.build();
    paragraph.layout(const ui.ParagraphConstraints(width: unbounded));
    final width = LayoutUnit.ceil(paragraph.maxIntrinsicWidth);
    // Without the breaks this is the paragraph the layout that follows
    // builds, so it is kept for that layout as a run of text alone is, and
    // the text is shaped twice rather than three times: a read on
    // developer.mozilla.org, which breaks its text anywhere, laid out 230
    // such runs. Spacers sized against no width, and spaces kept for
    // measuring alone, make a paragraph that is not the layout's.
    final kept =
        script.isRepeatable &&
        items.isNotEmpty &&
        !script.hasPlaceholders &&
        !builder.breaksOnlyInMinimum;
    if (!kept) {
      paragraph.dispose();
      return width;
    }
    engine.measured.keep(
      pass: engine.pass,
      block: block,
      items: items,
      script: script,
      paragraph: paragraph,
      spans: builder.spans,
      boxes: builder.boxes,
      edges: builder.edges,
      noWrap: builder.blockNoWrap,
    );
    return width;
  }

  (double, double) _runWidths(int block, List<int> items) {
    final builder = InlineBuilder(
      engine,
      blockNode: block,
      width: unbounded,
      mode: AtomicMode.measure,
      items: items,
    )..addAll(items);
    _atomicsNarrow = builder.atomicsNarrow && !builder.blockNoWrap;
    if (!builder.hasContent && !builder.hasPendingBreaks) return (0, 0);
    final script = builder.finish();
    // The widths turn on the script alone, boxes and all: a box measured
    // stands in it at its size.
    final known = engine.scripts.measure(script);
    if (known != null) return known;
    if (!builder.blockNoWrap) {
      // Plain text is measured from its words in Dart; the layout that
      // follows takes the script and breaks it into lines the same way.
      if (engine.plainLines.measure(script) case final plain?) {
        if (script.isRepeatable && items.isNotEmpty) {
          engine.measured.keep(
            pass: engine.pass,
            block: block,
            items: items,
            script: script,
            paragraph: null,
            spans: builder.spans,
            boxes: builder.boxes,
            edges: builder.edges,
            noWrap: builder.blockNoWrap,
          );
        }
        return plain;
      }
    }
    engine.measuredParagraphs++;
    final paragraph = script.build();
    paragraph.layout(const ui.ParagraphConstraints(width: unbounded));
    // Shaped widths are kept in sixty-fourths, as Chrome keeps them.
    final longest = switch (builder.wordsBrokenForMinimum &&
        !builder.blockNoWrap) {
      true => _wholeWordsWidth(block, items),
      false => LayoutUnit.ceil(paragraph.maxIntrinsicWidth),
    };
    // Text that never wraps cannot be squeezed below its full width.
    final result = (
      switch (builder.blockNoWrap) {
        true => longest,
        false => math.max(
          leastWidth(
            paragraph,
            inWords: builder.breaksInsideWords,
            text: script.plainText,
            spaced: _spacedText(builder, script),
          ),
          math.max(
            _gluedBoxes(paragraph, script),
            SoftHyphens.widestPiece(script, paragraph),
          ),
        ),
      },
      longest,
    );
    engine.scripts.storeMeasure(script, result.$1, result.$2);
    // Text alone makes the same paragraph at any width; the layout that
    // follows lays this one out again.
    if (!script.isRepeatable || items.isEmpty || builder.breaksOnlyInMinimum) {
      paragraph.dispose();
      return result;
    }
    // Spacers were sized against no width here, so a percentage of the line
    // would come out otherwise in layout.
    if (script.hasPlaceholders) {
      paragraph.dispose();
      return result;
    }
    engine.measured.keep(
      pass: engine.pass,
      block: block,
      items: items,
      script: script,
      paragraph: paragraph,
      spans: builder.spans,
      boxes: builder.boxes,
      edges: builder.edges,
      noWrap: builder.blockNoWrap,
    );
    return result;
  }
}
