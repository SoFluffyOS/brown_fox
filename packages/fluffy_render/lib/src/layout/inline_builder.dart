import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/arabic_joining.dart';
import 'package:fluffy_render/src/layout/baseline_shift.dart';
import 'package:fluffy_render/src/layout/bidi_controls.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/cloned_edges.dart';
import 'package:fluffy_render/src/layout/content_image.dart';
import 'package:fluffy_render/src/layout/intrinsic_sizes.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/preserved_space.dart';
import 'package:fluffy_render/src/layout/reading_direction.dart';
import 'package:fluffy_render/src/layout/text_transform.dart';
import 'package:fluffy_render/src/layout/wrap_marks.dart';
import 'package:fluffy_render/src/text/bidi/bidi.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/upright_text.dart';

/// How atomic inline boxes get their size while a paragraph is built.
enum AtomicMode {
  /// Lay the box out now, shrink-to-fit inside the run's width.
  layout,

  /// Reuse the size of the last layout.
  reuse,

  /// Use the box's max-content width, for intrinsic measurement.
  measure,

  /// Use the box's min-content width, for the minimum an intrinsic
  /// measurement finds: a box that can narrow adds only as much as its
  /// longest word to the narrowest its line can be.
  measureLeast,
}

/// Builds one `ui.Paragraph` for a stretch of inline-level nodes: applies the
/// CSS white-space rules, lays out inline element edges and atomic inline
/// boxes as placeholders, and records which code units belong to which node.
final class InlineBuilder {
  InlineBuilder(
    this.engine, {
    required this.blockNode,
    required this.width,
    required this.mode,
    this.indent = 0,
    this.breakIndent = 0,
    this.marker,
    this.collapseFrom = DocumentArena.noNode,
    this.isolatedEdges = const {},
    this.alignedApart,
    this.wrapMarks = false,
    this.minimumBreaks = true,
    int clampLines = 0,
    this.clampEnd = -1,
    FirstLine? firstLine,
    Set<int> cloneBreaks = const {},
    List<int> items = const [],
  }) : cloned = ClonedEdges(cloneBreaks),
       _firstLine = firstLine {
    var blockStyle = engine.style(blockNode);
    if (blockStyle.keywordOf(Prop.unicodeBidi) == Kw.plaintext) {
      // The text's first strong letter gives the direction its lines read
      // in (rules P2 and P3), not the block's `direction`.
      final roots = switch (items.isEmpty) {
        true => [blockNode],
        false => items,
      };
      if (_firstStrongDirection(roots) case final direction?) {
        blockStyle = engine.styles.withDirection(blockStyle, direction);
      }
    }
    _blockStyle = blockStyle;
    blockNoWrap =
        _keepsLines(blockStyle.whiteSpace) && !holdsWrappingText(engine, items);
    final clips =
        clampLines > 0 ||
        (blockStyle.keywordOf(Prop.textOverflow) == Kw.ellipsis &&
            blockStyle.whiteSpace == Kw.nowrap &&
            blockStyle.clipsContent);
    // Quirks mode lets a line of nothing but images ignore the text strut.
    final strut = !(engine.styles.quirksMode && _holdsOnlyImages(items));
    script = ParagraphScript(
      engine.text,
      blockStyle,
      ellipsis: clips,
      clampLines: clampLines,
      lineWidth: width,
      strut: strut,
      quirks: engine.styles.quirksMode,
      firstLine: firstLine,
    );
    if (indent != 0 || marker != null) _indentBy(indent, marker);
    // The room of an inside list marker holds content a line may end after.
    if (blockStyle.display == Kw.listItem) script.leadingIndent = 0;
  }

  /// `Kw.ltr` or `Kw.rtl` as the first letter of a strong direction in the
  /// text of [nodes] reads, past isolated inline elements and boxes; `null`
  /// when none has one.
  int? _firstStrongDirection(List<int> nodes) {
    final arena = engine.arena;
    int? walk(int node) {
      if (arena.tagAtom[node] == Atoms.text) {
        final text = arena.textOf(node);
        for (var index = 0; index < text.length; index++) {
          switch (BidiClass.of(text.codeUnitAt(index))) {
            case BidiClass.l:
              return Kw.ltr;
            case BidiClass.r || BidiClass.al:
              return Kw.rtl;
          }
        }
        return null;
      }
      if (!arena.isElement(node)) return null;
      if (node != blockNode) {
        final style = engine.style(node);
        if (style.isDisplayNone || _isAtomic(node, style)) return null;
        final isolated = switch (style.keywordOf(Prop.unicodeBidi)) {
          Kw.isolate || Kw.isolateOverride || Kw.plaintext => true,
          _ => false,
        };
        if (isolated) return null;
      }
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (walk(child) case final found?) return found;
        child = arena.flatNextSibling(child);
      }
      return null;
    }

    for (final node in nodes) {
      if (walk(node) case final found?) return found;
    }
    return null;
  }

  /// Whether [nodes] hold atomic boxes and blank text but no words or breaks.
  bool _holdsOnlyImages(List<int> nodes) {
    var atomics = 0;
    bool onlyImages(int node) {
      final arena = engine.arena;
      if (arena.tagAtom[node] == Atoms.text) {
        return arena.textOf(node).trim().isEmpty;
      }
      if (!arena.isElement(node)) return true;
      final style = engine.style(node);
      if (style.isDisplayNone || style.isOutOfFlow || style.isFloat) {
        return true;
      }
      if (arena.tagAtom[node] == Atoms.br) return false;
      if (_isAtomic(node, style)) {
        atomics++;
        return true;
      }
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (!onlyImages(child)) return false;
        child = arena.flatNextSibling(child);
      }
      return true;
    }

    for (final node in nodes) {
      if (!onlyImages(node)) return false;
    }
    return atomics > 0;
  }

  final LayoutEngine engine;
  final int blockNode;

  /// Where in the paragraph each atomic box laid out stands, by node.
  Map<int, int> get atomicAt => _atomicAt ?? const {};
  Map<int, int>? _atomicAt;

  /// Where the last line a line clamp keeps ends, written as a line break
  /// so the ellipsis follows its words as Chrome puts it; -1 for none.
  final int clampEnd;

  final double width;
  final AtomicMode mode;

  /// The `text-indent` of the first line, as leading space.
  final double indent;

  /// How far a list marker reaches about the first line's baseline, which
  /// the line is at least as tall as; the room before it stands that tall.
  final BoxExtent? marker;

  /// Whether the places text may wrap without a space are marked, so lines
  /// beside floats can end there (see [WrapMarks]).
  final bool wrapMarks;

  /// Where the first formatted line ends and the styles it is written in,
  /// when a `::first-line` style reaches the run.
  final FirstLine? _firstLine;

  /// The `text-indent` of each line after a forced break, for `each-line`.
  final double breakIndent;

  /// For a paragraph built again, the first atomic box its layout left out
  /// of it, so it is left out the same way.
  final int collapseFrom;

  /// Inline boxes split over lines whose edges are set by the way the box
  /// reads, not by the text around it: the box's start edge is written
  /// first, so lines break as Chrome breaks them, and what the box holds is
  /// isolated in its own direction, which puts that edge on the side the box
  /// starts on whichever way its text reads.
  final Set<int> isolatedEdges;

  /// For a paragraph built again, the inline elements its layout set apart
  /// to align them, so the same are set apart.
  final Set<int>? alignedApart;

  /// The edges of cloned boxes, written where lines start inside them.
  final ClonedEdges cloned;

  /// Whether the text carries break points inside words, which a paragraph's
  /// own min-content width does not see: the narrowest its lines can be is
  /// found by laying it out as narrow as it goes.
  var breaksInsideWords = false;

  /// Whether those break points are there for measuring alone, so a
  /// paragraph built for it must not stand in for the layout's.
  var breaksOnlyInMinimum = false;

  /// Whether a measured paragraph adds the break opportunities inside words
  /// that only its min-content counts (`overflow-wrap: anywhere`,
  /// `word-break: break-word`); without them its words are shaped whole,
  /// as its max-content is.
  final bool minimumBreaks;

  /// Whether break opportunities were added inside words for min-content
  /// alone, which part the words' shaping: their joined letters and kerned
  /// pairs.
  var wordsBrokenForMinimum = false;

  /// Whether the text being measured keeps its spaces, as `break-spaces` text
  /// does, so its narrowest line holds a word and the space after it.
  var measuresSpaces = false;

  /// Whether an atomic box met while measuring is narrower at its min-content
  /// width than at its max-content one.
  var atomicsNarrow = false;

  /// Atomic boxes left out of the paragraph, and the placeholder that
  /// stands for them, or `-1`.
  final List<int> tailNodes = [];
  int tailPlaceholder = -1;

  /// Whether boxes are being left out, and where their packed lines start.
  var _collapsed = false;
  var _tailTop = 0.0;

  /// The paragraph being written down.
  late final ParagraphScript script;
  late final ComputedStyle _blockStyle;

  final List<InlineSpan> spans = [];
  final List<InlineBoxRange> boxes = [];

  /// Where the paragraph holds the edges of inline boxes, in order.
  final List<int> edges = [];

  /// Atomic nodes in placeholder order; `-1` marks an edge spacer and
  /// `-2 - node` the icon slot of a broken image.
  final List<int> placeholders = [];

  var _length = 0;
  var _pendingSpace = false;

  /// The text node whose collapsed space is pending: the first of a run of
  /// white space, wherever it is written, owns the space and its font.
  var _pendingOwner = DocumentArena.noNode;

  /// Whether the last text written wraps and no box has opened since: a
  /// space that follows it, after the ends of boxes alone, is a place to
  /// wrap in Chrome even in text that does not wrap.
  var _wrapsBefore = false;

  /// [_wrapsBefore] as it stood when the pending space started.
  var _pendingWraps = false;

  /// The space a collapsed space waiting to be written is written as:
  /// [spaceChar], or a breaking space after text that wraps.
  String _pendingChar(String spaceChar) => switch (_pendingWraps) {
    true => ' ',
    false => spaceChar,
  };

  /// The text node being added, owner of the spaces it starts.
  var _textNode = DocumentArena.noNode;

  /// The style of the inline box being added, the one text goes in.
  late ComputedStyle _boxStyle = _blockStyle;

  /// Whether the last thing emitted was a collapsed space, so whitespace that
  /// follows it, even in the next inline box, adds nothing.
  var _afterSpace = false;
  var _pendingBreaks = 0;
  var _atLineStart = true;

  /// The character the text written last ends in, which `capitalize` reads
  /// the start of the next text against, as Chrome takes the last
  /// character of the text before: a space for the white space a text ends
  /// in, at the start and after an empty atomic box such as an image, a
  /// line break after a forced one, and a letter after an atomic box that
  /// holds something, whose own text Chrome runs on from.
  var _previousChar = 0x20;

  /// Whether anything that takes space was added.
  bool hasContent = false;

  int get length => _length;

  /// Whether a `<br>` or preserved newline is waiting to be emitted.
  bool get hasPendingBreaks => _pendingBreaks > 0;

  DocumentArena get _arena => engine.arena;

  /// Where in the paragraph each node [addAll] was given starts.
  final List<int> itemStarts = [];

  void addAll(List<int> nodes) {
    for (final node in nodes) {
      // Breaks are written when what follows them comes ("\n", then
      // "​\n" for each further one, see _lineBreaks), so a node after
      // them starts past them, on the line they start, and a `<br>` at its
      // own newline, as breakElementOffsets notes it.
      itemStarts.add(
        _length +
            switch ((_pendingBreaks, _arena.tagAtom[node] == Atoms.br)) {
              (0, _) => 0,
              (final count, true) => 2 * count,
              (final count, false) => 2 * count - 1,
            },
      );
      final split = _splitAncestors(node);
      if (split.isEmpty) {
        add(node);
        continue;
      }
      // Text of an inline split around a block still takes that inline's
      // decoration, as the pieces of a split inline do in a browser, and
      // the piece before the block opens with its start edge, the one after
      // it closes with its end edge.
      for (final inline in split.reversed) {
        final style = engine.style(inline);
        script.pushStyle(style, node: inline);
        if (_firstFlowItem(inline) == node) _splitEdge(inline, style, true);
      }
      add(node);
      for (final inline in split) {
        if (_lastFlowItem(inline) == node) {
          _splitEdge(inline, engine.style(inline), false);
        }
        script.pop();
      }
    }
  }

  /// Writes the start or the end edge of the inline [inline], split around
  /// a block, as its margin, border and padding there take room on the line.
  void _splitEdge(int inline, ComputedStyle style, bool start) {
    final metrics = BoxMetrics(style, width, engine.units);
    final left = metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft;
    final right =
        metrics.marginRight + metrics.borderRight + metrics.paddingRight;
    final reads = style.keywordOf(Prop.direction) == Kw.rtl;
    final edge = switch (start == reads) {
      true => right,
      false => left,
    };
    if (edge <= 0) return;
    _edge(
      edge,
      style,
      glued: script.canRoom(style, edge),
      closes: switch (start) {
        true => DocumentArena.noNode,
        false => inline,
      },
    );
  }

  /// The first node block flow takes from the inline [inline] split around
  /// a block, as LayoutEngine.flowChildren collects it.
  int _firstFlowItem(int inline) {
    var node = inline;
    while (true) {
      final before = switch (_arena.pseudoNodes.isEmpty) {
        true => DocumentArena.noNode,
        false => _arena.pseudoOf(node, before: true),
      };
      if (before != DocumentArena.noNode) return before;
      final child = _arena.flatFirstChild(node);
      if (child == DocumentArena.noNode || !_takenApart(child)) return child;
      node = child;
    }
  }

  /// The last node block flow takes from the inline [inline] split around a
  /// block.
  int _lastFlowItem(int inline) {
    var node = inline;
    while (true) {
      final after = switch (_arena.pseudoNodes.isEmpty) {
        true => DocumentArena.noNode,
        false => _arena.pseudoOf(node, before: false),
      };
      if (after != DocumentArena.noNode) return after;
      final child = _lastChild(node);
      if (child == DocumentArena.noNode || !_takenApart(child)) return child;
      node = child;
    }
  }

  int _lastChild(int node) {
    var last = DocumentArena.noNode;
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      last = child;
      child = _arena.flatNextSibling(child);
    }
    return last;
  }

  /// Whether block flow takes the children of [node] in its place: a
  /// `contents` box, or an inline split around a block of its own.
  bool _takenApart(int node) {
    if (!_arena.isElement(node)) return false;
    final display = engine.style(node).display;
    return display == Kw.contents || engine.splitsAroundBlock(node);
  }

  /// The inline elements between [node] and the block, innermost first,
  /// that block flow split around a block of theirs.
  List<int> _splitAncestors(int node) {
    var parent = _arena.flatParent(node);
    if (parent == blockNode || parent == DocumentArena.noNode) return const [];
    final chain = <int>[];
    while (parent != blockNode && parent != DocumentArena.noNode) {
      if (engine.style(parent).display == Kw.inline) chain.add(parent);
      parent = _arena.flatParent(parent);
    }
    return chain;
  }

  /// Whether every item added at the top level was an atomic box or
  /// collapsible spaces.
  bool plainAtomics = true;
  var _nesting = 0;

  /// Stands for the lines of items left out at the start: a placeholder as
  /// wide as the line and [height] tall, on lines of its own.
  void addHead(double height) {
    script.pushUndecorated();
    _addLine(height);
    script.pop();
    // What follows packs from below the lines left out, so the boxes far
    // past the part of the page being laid out are estimated and left to
    // the tail where they are, not as far again below the head: a slice
    // that went on with a page of 1,400 inline blocks built a paragraph of
    // every box from where the head ended to as far below it again.
    _packY += height;
    placeholders.add(-1);
    _length++;
    _markContent();
    _emitRaw('\n');
    _atLineStart = true;
  }

  void add(int node) {
    if (_collapsed) {
      _addToTail(node);
      return;
    }
    if (_nesting == 0 && plainAtomics) {
      final isAtom = switch (_arena.isElement(node)) {
        true => _isAtomic(node, engine.style(node)),
        false => engine.isCollapsibleBlank(node),
      };
      if (!isAtom) plainAtomics = false;
    }
    _nesting++;
    try {
      _add(node);
    } finally {
      _nesting--;
    }
  }

  void _add(int node) {
    final tag = _arena.tagAtom[node];
    if (tag == Atoms.text) {
      _laidOut(node);
      _addText(node);
      return;
    }
    if (!_arena.isElement(node)) return;
    final style = engine.style(node);
    if (style.isDisplayNone || style.isFloat) return;
    if (style.isOutOfFlow) {
      script.outOfFlowElements.add(node);
      script.outOfFlowNotes
        ..add(_length)
        ..add(_pendingBreaks)
        ..add(switch (_pendingSpace) {
          true => 1,
          false => 0,
        });
      return;
    }
    if (tag == Atoms.br) {
      _laidOut(node);
      _pendingSpace = false;
      // Each break after the first in a row is written after a zero-width
      // space (see _lineBreaks).
      script.breakElements.add(node);
      script.breakElementOffsets.add(_length + 2 * _pendingBreaks);
      if (_pendingBreaks == 0) _breaksStyle = style;
      _pendingBreaks++;
      script.clearNextBreak = _bothClears(
        script.clearNextBreak,
        style.clearSide,
      );
      return;
    }
    if (tag == Atoms.img && _isBrokenWithAlt(node, style)) {
      _laidOut(node);
      _addAlt(node, style);
      return;
    }
    if (_isAtomic(node, style)) {
      _addAtomic(node, style, shift: _baselineShift(node, style) ?? 0);
      return;
    }
    // Text raised or lowered off the baseline is placed as a box of its own:
    // a paragraph has no way to shift a run.
    if (_baselineShift(node, style) case final shift?) {
      _addAtomic(node, style, shift: shift, glued: true);
      _setApart(node, style);
      return;
    }
    if (_alignsAsBox(node, style)) {
      script.alignedApart.add(node);
      _addAtomic(node, style, inlineBox: true, glued: true);
      _setApart(node, style);
      // The space it ends in stays in it, and the spaces after it collapse
      // into that one.
      if (_endsInSpace(node, style) && _followedByContent(node)) {
        _afterSpace = true;
      }
      return;
    }
    _laidOut(node);
    if (style.display == Kw.contents) {
      _addChildren(node);
      return;
    }
    _addInline(node, style);
  }

  /// Records the box just added as the inline element [node] set apart,
  /// with the text it holds inside the controls its `unicode-bidi` stands
  /// for, and glues what follows to it.
  void _setApart(int node, ComputedStyle style) {
    final at = script.lastBoxAt;
    script.inlineBoxes.add(at);
    final lays = switch (mode) {
      AtomicMode.layout || AtomicMode.reuse => true,
      AtomicMode.measure || AtomicMode.measureLeast => false,
    };
    if (lays) {
      final text = _arena.textContent(node);
      script.boxTexts[at] = switch (BidiControls.around(style)) {
        null => text,
        (:final open, :final close) => '$open$text$close',
      };
    }
    _glueAfter(node);
  }

  /// Clears the layout flag of an inline node laid out as part of its
  /// block's lines, as block layout does for boxes. A flag left raised would
  /// stop a later change below it from reaching the block, since raising
  /// stops at the first ancestor already raised. An atomic box clears its own
  /// when it is laid out.
  void _laidOut(int node) {
    if (mode != AtomicMode.layout) return;
    _arena.dirtyFlags[node] &= ~DirtyFlags.layout;
  }

  /// Whether [node] is a picture that did not load shown as its `alt`
  /// text: one in a line, whatever size it is given, except in quirks mode,
  /// where a width and a height keep its box. One with no `alt` attribute
  /// is only its icon, unless it has both sizes, which keep its box in any
  /// mode. The user-agent sheet makes pictures `inline-block`, so that
  /// counts as in a line too.
  bool _isBrokenWithAlt(int node, ComputedStyle style) {
    if (!engine.replaced.isBroken(node)) return false;
    final alt = _arena.attribute(node, _alt);
    final textless = (alt ?? '').trim().isEmpty;
    if (alt != null && textless) return false;
    final inLine =
        style.display == Kw.inline || style.display == Kw.inlineBlock;
    if (!inLine) return false;
    final sized = BrokenAlt.isSized(engine, node, style);
    if (textless) return !sized;
    // One made an inline block by the page keeps the box its sizes give.
    final madeInlineBlock = style.numberOf(Prop.replacedInline) != 1;
    if (sized && madeInlineBlock) return false;
    return !(engine.styles.quirksMode && sized);
  }

  late final int _alt = _arena.atoms.intern('alt');

  /// A picture that did not load, shown as its icon and its `alt` in an
  /// inline block that shrinks to fit the line and wraps the text.
  void _addAlt(int node, ComputedStyle style) {
    final alt = BrokenAlt.textOf(engine, node);
    if (_pendingSpace && _pendingBreaks == 0) _flushPending();
    final shown = BrokenAlt.shownStyle(engine, node);
    final styleId = BrokenAlt.shownStyleId(engine, node);
    // Spacing around the text is not underlined, as in a browser.
    script.pushPlainStyle(shown);
    final metrics = BoxMetrics(style, width, engine.units);
    final leading =
        metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft;
    final trailing =
        metrics.marginRight + metrics.borderRight + metrics.paddingRight;
    if (leading > 0) _spacer(leading);
    _flushPending();
    if (mode == AtomicMode.measure) {
      _measureAlt(alt, shown, styleId);
      if (trailing > 0) _spacer(trailing);
      script.pop();
      return;
    }
    // The icon and the text are one inline block, as Chrome draws the
    // fallback: the icon floated at the top left and the text beside and
    // below it, as wide as the line allows between its longest word and
    // the whole text, at least as tall as the icon, and standing on the
    // first line's baseline; the box's own vertical padding, border and
    // margin go around it. The painter draws both in it.
    final above = metrics.marginTop + metrics.borderTop + metrics.paddingTop;
    final below =
        metrics.marginBottom + metrics.borderBottom + metrics.paddingBottom;
    final room = width - leading - trailing;
    // The box keeps within the picture's min-width and max-width, as
    // Chrome sizes it: a max-width of 100% wraps the text at its line.
    final sides =
        metrics.borderLeft +
        metrics.paddingLeft +
        metrics.borderRight +
        metrics.paddingRight;
    final boxWidth =
        BoxMetrics.clampWidth(
          style,
          BrokenAlt.fitWidth(engine, alt, shown, styleId, room) + sides,
          width,
          engine.units,
        ) -
        sides;
    final (inner, baseline) = BrokenAlt.linesAt(
      engine,
      alt,
      shown,
      styleId,
      boxWidth,
    );
    final begin = _length;
    final boxHeight = above + inner + below;
    final (align, raised) = _placeOnLine(
      node,
      style,
      boxHeight,
      onBaseline: above + baseline + (_baselineShift(node, style) ?? 0),
    );
    script.addPlaceholder(
      boxWidth,
      boxHeight,
      baselineOffset: raised,
      align: align,
    );
    placeholders.add(-2 - node);
    _length++;
    spans.add(InlineSpan(node, begin, _length));
    hasContent = true;
    _atLineStart = false;
    _afterSpace = false;
    if (trailing > 0) _spacer(trailing);
    script.pop();
  }

  /// Stands for the icon and [alt] while widths are measured: pieces no
  /// wider than the longest word, with a break between each, so the line
  /// may be as narrow as that word and is as wide as the whole text.
  void _measureAlt(String alt, ComputedStyle shown, int styleId) {
    final (narrowest, widest) = BrokenAlt.widthsOf(
      engine,
      alt,
      shown,
      styleId,
    );
    final piece = math.max(narrowest, widest / _altPieces);
    var left = widest;
    while (left > 0) {
      final next = math.min(piece, left);
      script.addPlaceholder(next, 0, baselineOffset: 0);
      placeholders.add(-1);
      _length++;
      left -= next;
    }
    _markContent();
    _atLineStart = false;
    _afterSpace = false;
  }

  static const int _altPieces = 64;

  /// Side of the icon a browser draws before the `alt` of a broken image.
  static const double brokenIconSize = BrokenAlt.iconSize;

  bool _isAtomic(int node, ComputedStyle style) =>
      _atomicIn(engine, node, style);

  static bool _atomicIn(LayoutEngine engine, int node, ComputedStyle style) {
    final display = style.display;
    if (display == Kw.inlineBlock ||
        display == Kw.inlineFlex ||
        display == Kw.inlineGrid ||
        display == Kw.inlineTable) {
      return true;
    }
    return engine.measureReplaced(node, style) != null;
  }

  /// Whether the inline [node] holds nothing but white space that
  /// collapses, and no generated boxes.
  bool _holdsNoContent(int node, [int depth = 0]) {
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final empty =
          engine.isCollapsibleBlank(child) || _isEmptyBox(child, depth);
      if (!empty) return false;
      child = _arena.flatNextSibling(child);
    }
    if (_arena.pseudoNodes.isEmpty) return true;
    return _arena.pseudoOf(node, before: true) == DocumentArena.noNode &&
        _arena.pseudoOf(node, before: false) == DocumentArena.noNode;
  }

  /// Whether [node] is an inline element that shows nothing, as its parent
  /// is looked at by [_holdsNoContent]: no edges across, no controls that
  /// order its text, and nothing in it; one that is not shown at all too.
  bool _isEmptyBox(int node, int depth) {
    if (depth > 8 || !_arena.isElement(node)) return false;
    final style = engine.style(node);
    if (style.isDisplayNone) return true;
    final bare =
        style.display == Kw.inline &&
        !style.isOutOfFlow &&
        !style.isFloat &&
        BidiControls.around(style) == null &&
        style.pxOf(Prop.marginLeft) == 0 &&
        style.pxOf(Prop.marginRight) == 0 &&
        style.pxOf(Prop.paddingLeft) == 0 &&
        style.pxOf(Prop.paddingRight) == 0 &&
        style.pxOf(Prop.borderLeftWidth) == 0 &&
        style.pxOf(Prop.borderRightWidth) == 0;
    return bare && _holdsNoContent(node, depth + 1);
  }

  /// The [boxes] of empty inline boxes met while a space waited, which
  /// stand after the space once it is written.
  final List<int> _boxesBeforeSpace = [];

  void _addChildren(int node) {
    final hasPseudo = _arena.pseudoNodes.isNotEmpty;
    if (hasPseudo) {
      final before = _arena.pseudoOf(node, before: true);
      if (before != DocumentArena.noNode) add(before);
    }
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      add(child);
      child = _arena.flatNextSibling(child);
    }
    if (!hasPseudo) return;
    final after = _arena.pseudoOf(node, before: false);
    if (after != DocumentArena.noNode) add(after);
  }

  void _addInline(int node, ComputedStyle style) {
    final metrics = BoxMetrics(style, width, engine.units);
    final left = metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft;
    final right =
        metrics.marginRight + metrics.borderRight + metrics.paddingRight;
    // A box with an inline margin, border or padding makes its line, empty
    // as the box is, as Chrome keeps it (CSS 2.1 counts a line as empty
    // only while its boxes have none).
    if (metrics.marginLeft != 0 ||
        metrics.borderLeft != 0 ||
        metrics.paddingLeft != 0 ||
        metrics.marginRight != 0 ||
        metrics.borderRight != 0 ||
        metrics.paddingRight != 0) {
      hasContent = true;
    }
    // The edges at the two ends of a box stand on the sides they name,
    // whichever way the box reads, as Chrome puts the edges of a box that
    // stands on one line. An edge written as room in the text is placed as
    // the text is, so the one written first stands on the right where the
    // text there reads from the right. A spacer stays where it is written,
    // and a box of text that reads from the right that is longer than a line
    // is split, which then has the edge a line needs first: the box's
    // start, on the right.
    final reads = style.keywordOf(Prop.direction) == Kw.rtl;
    final splits = reads && _splitsFromRight(node, left + right);
    // A box isolated by its own style writes its edges as room inside an
    // isolate too, where they stay with it and stand on the sides it reads
    // from: as spacers outside its controls the line could break between
    // a spacer and the isolate it opens.
    final ownIsolate = switch (style.keywordOf(Prop.unicodeBidi)) {
      Kw.isolate || Kw.isolateOverride || Kw.plaintext => true,
      _ => false,
    };
    final glued =
        (BidiControls.around(style) == null || ownIsolate) &&
        (left <= 0 || script.canRoom(style, left)) &&
        (right <= 0 || script.canRoom(style, right));
    final isolated =
        glued &&
        (isolatedEdges.contains(node) || (ownIsolate && left + right > 0));
    // An edge is neutral room, which bidi sets the way of the text around
    // it: where that is not the way of the text the box opens with, a mark
    // of the box's way before it keeps it beside that text, on the side
    // the text starts from, as Chrome keeps a box's edges with it when the
    // line wraps between the text around it.
    final opening = _firstReading(node);
    final opensWithObject = glued && !isolated && _opensWithObject(node);
    final pinsStart =
        glued &&
        !isolated &&
        opening != 0 &&
        !opensWithObject &&
        _flowsFromRight(script.lastReading, opening) != (opening > 0);
    // A box that opens with an object, neutral to bidi, has its edges where
    // its own way puts them: its start on the side it reads from.
    final startsRight = switch ((glued, isolated, pinsStart)) {
      _ when opensWithObject => reads,
      (true, true, _) => reads,
      (true, false, true) => opening > 0,
      (true, false, false) => _flowsFromRight(script.lastReading, opening),
      (false, _, _) => splits,
    };
    final leading = switch (startsRight) {
      true => right,
      false => left,
    };
    // A collapsed space belongs to the text that produced it, not to the
    // inline box that follows, so it is neither underlined nor tinted by it.
    // Before a box with nothing in it and no edges it waits for what comes
    // next, so at the end of the paragraph it is trimmed with the line's
    // other trailing spaces, as Chrome trims it; the box stands after it if
    // it is written.
    final holdsNothing =
        left <= 0 &&
        right <= 0 &&
        !isolated &&
        BidiControls.around(style) == null &&
        _holdsNoContent(node);
    final waits = _pendingSpace && _pendingBreaks == 0 && holdsNothing;
    if (_pendingSpace && _pendingBreaks == 0 && !waits) _flushPending();
    // The breaks of a <br> before a box that holds something end the line
    // before it, outside the box, so its line height does not reach back
    // to the line they end, as Chrome keeps them out of it. An empty box
    // stands on the line they open too when something follows it there.
    final opensLine =
        _pendingBreaks > 0 && (!holdsNothing || _followedByContent(node));
    if (opensLine) _flushPending();
    // An empty box after the breaks that end the block stands on the line
    // they would open, which holds nothing and is no line, so Chrome gives
    // the line they end none of its height: it is written there in the
    // style of the box it stands in.
    final afterLastBreak = _pendingBreaks > 0 && holdsNothing && !opensLine;
    script.pushStyle(switch (afterLastBreak) {
      true => _boxStyle,
      false => style,
    }, node: node);
    _wrapsBefore = false;
    _placeRelative(node, style);
    // The outermost box whose text does not wrap: the boxes inside it are
    // no place to break.
    final opensNoWrap =
        _noWrapScope == DocumentArena.noNode && _needsNbsp(style.whiteSpace);
    if (opensNoWrap) {
      _noWrapScope = node;
      _noWrapStart = _length;
    }
    final outer = _boxStyle;
    _boxStyle = style;
    if (isolated) {
      _addControls(switch (reads) {
        true => _rightToLeftIsolate,
        false => _leftToRightIsolate,
      });
    }
    if (pinsStart && leading > 0) _addControls(_markOf(opening));
    final first = _length;
    if (leading > 0) _edge(leading, style, glued: glued);
    if (leading > 0) _afterStartEdge = true;
    final leadingSpacer = switch (leading > 0) {
      true => edges.last,
      false => -1,
    };
    var start = _length;
    final breaksBefore = _pendingBreaks;
    final bidi = BidiControls.around(style);
    if (bidi != null) _addControls(bidi.open);
    final clones =
        glued &&
        left + right > 0 &&
        style.keywordOf(Prop.boxDecorationBreak) == Kw.clone;
    if (clones) {
      script.holdsClonedBoxes = true;
      cloned.open(node, style, switch (reads) {
        true => right,
        false => left,
      });
    }
    _addChildren(node);
    if (clones) cloned.close();
    if (bidi != null) _addClosing(bidi.close, node);
    final end = _length;
    _boxStyle = outer;
    // The line breaks of a <br> before the box, written with its first
    // text, end the line before it and are none of its own.
    if (breaksBefore > 0 && _breaksAt == start) {
      start = math.min(start + _breaksLength, end);
    }
    // An empty box keeps its place too, for script reading its rects.
    if (waits) _boxesBeforeSpace.add(boxes.length);
    boxes.add(InlineBoxRange(node, start, end));
    // The end edge is kept beside the text the box closes with the same
    // way, unless a space waits to hang there.
    final closing = script.lastReading;
    final pinsEnd =
        glued &&
        !isolated &&
        !opensWithObject &&
        !_pendingSpace &&
        end > start &&
        closing != 0 &&
        _flowsFromRight(closing, _readingAfter(node)) != (closing > 0);
    final endsLeft = switch ((glued, isolated, pinsEnd)) {
      _ when opensWithObject => reads,
      (true, true, _) => reads,
      (true, false, true) => closing > 0,
      (true, false, false) => _flowsFromRight(closing, _readingAfter(node)),
      (false, _, _) => splits,
    };
    final trailing = switch (endsLeft) {
      true => left,
      false => right,
    };
    if (trailing > 0) _edge(trailing, style, glued: glued, closes: node);
    if (pinsEnd && trailing > 0) _addControls(_markOf(closing));
    final controlledEdges = bidi != null && !glued && leading + trailing > 0;
    if (controlledEdges) {
      final trailingSpacer = switch (trailing > 0) {
        true => edges.last,
        false => -1,
      };
      final (leftSpacer, rightSpacer) = switch (startsRight) {
        true => (trailingSpacer, leadingSpacer),
        false => (leadingSpacer, trailingSpacer),
      };
      script.controlledBoxes.addAll([leftSpacer, rightSpacer, start, end]);
    }
    if (isolated) _addClosing(_popIsolate, node);
    // Chrome counts the start edge of a box first, the left one where the
    // box reads from the left: edges written the other way round, for the
    // text around them, break a box split over lines elsewhere.
    final (startEdge, endEdge) = switch (reads) {
      true => (right, left),
      false => (left, right),
    };
    final turned =
        glued &&
        !isolated &&
        left != right &&
        (leading != startEdge || trailing != endEdge);
    if (turned && _length > first) {
      script.edgeSuspects
        ..add(node)
        ..add(first)
        ..add(_length - 1);
    }
    if (_noWrapScope == node) {
      _noWrapScope = DocumentArena.noNode;
      _keptAfter = -1;
    }
    // A box that closes holding nothing leaves no start edge waiting for its
    // content: an object after it may start the next line.
    _afterStartEdge = false;
    script.pop();
  }

  /// Gives the inline box [node] the shift its `position: relative` asks
  /// for, which moves what it holds but not its line: a percentage across
  /// is of the line's width; one down, of a height lines do not know,
  /// counts as auto, as for a block whose containing block's height
  /// depends on its content.
  void _placeRelative(int node, ComputedStyle style) {
    final store = engine.store;
    store.offsetX[node] = 0;
    store.offsetY[node] = 0;
    if (style.position != Kw.relative) return;
    double? edge(int prop, {required bool across}) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (!across && style.percentOf(prop) != 0) return null;
      return style.lengthOf(prop, width);
    }

    final left = edge(Prop.left, across: true);
    final right = edge(Prop.right, across: true);
    final top = edge(Prop.top, across: false);
    final bottom = edge(Prop.bottom, across: false);
    store.offsetX[node] = left ?? -(right ?? 0);
    store.offsetY[node] = top ?? -(bottom ?? 0);
  }

  /// The outermost inline box being written whose text does not wrap, and
  /// where it starts.
  var _noWrapScope = DocumentArena.noNode;
  var _noWrapStart = 0;

  /// The offset just past an atomic box in [_noWrapScope], kept from being
  /// a line's end once more of the scope follows it; -1 for none.
  var _keptAfter = -1;

  /// Whether the last thing written is the start edge of a box, nothing of
  /// what it holds yet.
  var _afterStartEdge = false;

  /// Keeps the line from ending at [_keptAfter] now that the scope goes on.
  void _keepPendingBreak() {
    _afterStartEdge = false;
    if (_keptAfter < 0) return;
    if (_noWrapScope != DocumentArena.noNode) _keepBreakAt(_keptAfter);
    _keptAfter = -1;
  }

  void _keepBreakAt(int offset) {
    script
      ..keptBreaks.add(offset)
      ..gluesBoxes = true;
  }

  /// Notes the atomic box of [style] about to be written at [_length] in a
  /// scope that does not wrap: no line ends before it after the scope's
  /// start, unless the box it stands in wraps again, as a span set back to
  /// `white-space: normal` inside the scope does.
  void _keepAroundAtomic(ComputedStyle style) {
    // A box's start edge goes with what it holds first, an object too,
    // which the text engine would break before.
    if (_afterStartEdge) _keepBreakAt(_length);
    _keepPendingBreak();
    if (!_keepsBreaks(style)) return;
    if (_length > _noWrapStart) _keepBreakAt(_length);
  }

  /// After an atomic box of [style] in a scope that does not wrap, the line
  /// may not end there once the scope goes on.
  void _keepAfterAtomic(ComputedStyle style) {
    if (_keepsBreaks(style)) _keptAfter = _length;
  }

  /// Whether an atomic box of [style] stands in text that does not wrap.
  bool _keepsBreaks(ComputedStyle style) =>
      _noWrapScope != DocumentArena.noNode && _needsNbsp(style.whiteSpace);

  /// The mark of the way [reading] reads: 1 from the right, else from the
  /// left.
  static String _markOf(int reading) => switch (reading > 0) {
    true => _rightToLeftMark,
    false => _leftToRightMark,
  };

  static const String _leftToRightMark = '\u200E';
  static const String _rightToLeftMark = '\u200F';
  static const String _leftToRightIsolate = '\u2066';
  static const String _rightToLeftIsolate = '\u2067';
  static const String _popIsolate = '\u2069';

  /// Whether a neutral character between letters that read [before] and
  /// [after] (1 from the right, -1 from the left, 0 for none) is set from
  /// right to left: between letters that read alike it takes their way, and
  /// otherwise the block's.
  bool _flowsFromRight(int before, int after) {
    final blockStyle = engine.style(blockNode);
    final blockReads = switch (blockStyle.keywordOf(Prop.direction)) {
      Kw.rtl => 1,
      _ => -1,
    };
    final first = switch (before) {
      0 => blockReads,
      _ => before,
    };
    final second = switch (after) {
      0 => blockReads,
      _ => after,
    };
    return switch (first == second) {
      true => first > 0,
      false => blockReads > 0,
    };
  }

  /// How the first letter after the box [node] in its block reads, 0 when
  /// there is none.
  int _readingAfter(int node) {
    var cursor = node;
    while (cursor != blockNode && cursor != DocumentArena.noNode) {
      var next = _arena.flatNextSibling(cursor);
      while (next != DocumentArena.noNode) {
        final reading = _readingIn(next);
        if (reading != 0) return reading;
        next = _arena.flatNextSibling(next);
      }
      cursor = _arena.flatParent(cursor);
    }
    return 0;
  }

  /// How the first letter in [node], a text or an element, reads.
  int _readingIn(int node) {
    if (_arena.isElement(node)) return _firstReading(node);
    if (_arena.tagAtom[node] != Atoms.text) return 0;
    final text = _arena.textOf(node);
    final scanned = math.min(text.length, _directionScan);
    for (var index = 0; index < scanned; index++) {
      final reading = ReadingDirection.of(text.codeUnitAt(index));
      if (reading != 0) return reading;
    }
    return 0;
  }

  /// The edge of an inline box [width] across, which Chrome keeps with the
  /// text it touches: no line breaks between them unless a space does.
  /// Written as a no-break space that advances as far as the edge is wide, or
  /// as a spacer where no glyph size gives that. The end of the box [closes]
  /// right after a space that a line may end at stays on that line, as
  /// Chrome keeps it, past the end of the line if need be: it hangs there
  /// with the space, written as one. At the end of the block the space is
  /// dropped and the end goes with the text before it.
  void _edge(
    double edge,
    ComputedStyle style, {
    required bool glued,
    int closes = DocumentArena.noNode,
  }) {
    // Spaces kept and free to wrap hang at the end of a line as collapsed
    // ones do, and the end of a box after them with them.
    final afterKeptSpace =
        _blockStyle.whiteSpace == Kw.preWrap &&
        script.endsInSpace &&
        !_atLineStart;
    final afterSpace =
        (_pendingSpace &&
            _pendingBreaks == 0 &&
            !_atLineStart &&
            !_needsNbsp(_blockStyle.whiteSpace)) ||
        afterKeptSpace ||
        script.endsInHangingEdge;
    final closesAfterSpace = afterSpace && closes != DocumentArena.noNode;
    final followed = closesAfterSpace && _followedByContent(closes);
    final endsBlock = closesAfterSpace && !followed;
    final hangs = glued && followed && _blockStyle.textAlign != Kw.justify;
    if (!endsBlock) _flushPending();
    if (hangs) script.hangingEdges.add(_length);
    if (!glued || !script.addRoom(style, edge, glued: !hangs, edge: true)) {
      // A space nothing follows on the line is dropped with the line's end,
      // before a spacer as before a room.
      if (!endsBlock) _flushPending();
      edges.add(_length);
      _spacer(edge, keepsSpace: endsBlock);
      return;
    }
    edges.add(_length);
    _length++;
  }

  /// Whether something that takes room in the line follows the inline box
  /// [node] in its block, before a block or a line break that ends the
  /// line.
  bool _followedByContent(int node) {
    var cursor = node;
    while (cursor != blockNode && cursor != DocumentArena.noNode) {
      var next = _arena.flatNextSibling(cursor);
      while (next != DocumentArena.noNode) {
        if (_arena.isElement(next)) {
          // A line ends at a break, which drops the space before it.
          if (_arena.tagAtom[next] == Atoms.br) return false;
          final style = engine.style(next);
          // An empty box after it is no content either.
          final skipped =
              style.isDisplayNone ||
              style.isOutOfFlow ||
              style.isFloat ||
              _isEmptyBox(next, 0);
          if (!skipped) return _flowsInLine(style.display);
        } else if (_arena.tagAtom[next] == Atoms.text &&
            _arena.textOf(next).trim().isNotEmpty) {
          return true;
        }
        next = _arena.flatNextSibling(next);
      }
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether the text of the inline element [node] ends in a space that
  /// collapses.
  bool _endsInSpace(int node, ComputedStyle style) {
    final collapses = switch (style.whiteSpace) {
      Kw.normal || Kw.nowrap => true,
      _ => false,
    };
    if (!collapses) return false;
    final text = _arena.textContent(node);
    return text.isNotEmpty &&
        _isCollapsibleSpace(text.codeUnitAt(text.length - 1));
  }

  /// Whether [blockNode] is an inline element laid out as a box of its own
  /// and the line it stands on holds more after it.
  bool _lineGoesOnAfterBlock() {
    if (_blockStyle.display != Kw.inline) return false;
    var cursor = blockNode;
    while (cursor != DocumentArena.noNode) {
      var next = _arena.flatNextSibling(cursor);
      while (next != DocumentArena.noNode) {
        if (_arena.isElement(next)) {
          if (_arena.tagAtom[next] == Atoms.br) return false;
          final style = engine.style(next);
          final skipped =
              style.isDisplayNone || style.isOutOfFlow || style.isFloat;
          if (!skipped) return _flowsInLine(style.display);
        } else if (_arena.tagAtom[next] == Atoms.text &&
            _arena.textOf(next).trim().isNotEmpty) {
          return true;
        }
        next = _arena.flatNextSibling(next);
      }
      cursor = _arena.flatParent(cursor);
      if (cursor == DocumentArena.noNode) return false;
      final display = engine.style(cursor).display;
      if (display != Kw.inline && display != Kw.contents) return false;
    }
    return false;
  }

  static bool _flowsInLine(int display) =>
      display == Kw.inline ||
      display == Kw.inlineBlock ||
      display == Kw.inlineFlex ||
      display == Kw.inlineGrid ||
      display == Kw.inlineTable ||
      display == Kw.contents;

  /// Whether the inline box [node], with [edges] of margin, border and
  /// padding, holds text that reads from the right and is longer than the
  /// line, so it is split over lines.
  bool _splitsFromRight(int node, double edges) {
    if (edges <= 0 || !_textReadsFromRight(node)) return false;
    return engine.intrinsic.maxContent(node) + edges > width;
  }

  /// Whether the first letter below [node] reads from the right.
  bool _textReadsFromRight(int node) => _firstReading(node) > 0;

  /// How the first letter below [node] reads: 1 from the right, -1 from the
  /// left, 0 when there is none.
  int _firstReading(int node) {
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      var reading = 0;
      if (_arena.tagAtom[child] == Atoms.text) {
        final text = _arena.textOf(child);
        final scanned = math.min(text.length, _directionScan);
        for (var index = 0; index < scanned && reading == 0; index++) {
          reading = ReadingDirection.of(text.codeUnitAt(index));
        }
      } else if (_arena.isElement(child)) {
        reading = _firstReading(child);
      }
      if (reading != 0) return reading;
      child = _arena.flatNextSibling(child);
    }
    return 0;
  }

  static const int _directionScan = 64;

  /// Whether what the inline [node] holds first is an atomic box, an image
  /// or an inline block, before any text: the box neutral bidi sets the way
  /// of the block there, which a mark of the text's way would turn.
  bool _opensWithObject(int node) {
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (_arena.tagAtom[child] == Atoms.text) {
        if (_arena.textOf(child).trim().isNotEmpty) return false;
      } else if (_arena.isElement(child)) {
        final style = engine.style(child);
        if (!style.isDisplayNone) {
          if (_isAtomic(child, style)) return true;
          if (style.display == Kw.inline) return _opensWithObject(child);
          return false;
        }
      }
      child = _arena.flatNextSibling(child);
    }
    return false;
  }

  /// Writes the formatting characters [controls], which take no room, so
  /// the paragraph orders the text between them as the element's
  /// `unicode-bidi` asks.
  void _addControls(String controls) {
    _flushPending();
    script.addText(controls);
    _length += controls.length;
  }

  /// Writes [controls] that close the inline box [node]. A space before
  /// them that nothing after the box follows on its line stays pending, for
  /// the line's end drops it, as Chrome drops it: written before them it
  /// would be kept, as the text engine trims no space a control follows.
  void _addClosing(String controls, int node) {
    final dropsSpace =
        _pendingSpace && _pendingBreaks == 0 && !_followedByContent(node);
    if (!dropsSpace) _flushPending();
    script.addText(controls);
    _length += controls.length;
  }

  static bool _isCollapsibleSpace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D;

  void _indentBy(double room, [BoxExtent? extent]) {
    _flushPending();
    script.addIndent(room, extent: extent);
    placeholders.add(-1);
    _length++;
  }

  void _spacer(double spacerWidth, {bool keepsSpace = false}) {
    if (!keepsSpace) _flushPending();
    script.addSpacer(spacerWidth);
    placeholders.add(-1);
    _length++;
  }

  /// Whether the inline box [node] is aligned on the line as a box of its
  /// own: `vertical-align: middle` centres it by its line height and `top`,
  /// `bottom`, `text-top` and `text-bottom` put its line height against the
  /// line or the parent's text, none of which a paragraph can shift a run
  /// by. Only a box that fits on one line, so keeping it whole breaks no
  /// line differently; its background and border are still drawn around
  /// its text and padding, and only its line height box counts in the
  /// line.
  bool _alignsAsBox(int node, ComputedStyle style) {
    if (alignedApart case final known?) return known.contains(node);
    final aligned = switch (style.keywordOf(Prop.verticalAlign)) {
      Kw.middle || Kw.top || Kw.bottom || Kw.textTop || Kw.textBottom => true,
      _ => false,
    };
    if (!aligned) return false;
    if (style.display != Kw.inline) return false;
    if (_arena.flatFirstChild(node) == DocumentArena.noNode) return false;
    // Measured for its intrinsic widths, the box may yet break: kept whole,
    // its text would add no break opportunity to the min-content width.
    final measuring = width >= IntrinsicSizer.unbounded;
    if (measuring) return false;
    return engine.intrinsic.maxContent(node) <= width;
  }

  /// Keeps an inline element set apart as a box with the text before it
  /// where the line breaking rules give no break between that text and its
  /// own, as Chrome lays both out as one text: `3.13.7<sup>[3]</sup>`.
  /// Where they give one with no space there, as in `word.<sup>[3]</sup>`,
  /// it is marked, so a line beside a float can end at it.
  void _glueBefore(int node) {
    final before = script.lastUnit;
    // Right after an inline element set apart that is not glued to it,
    // the text engine would keep the two boxes on one line.
    final afterInlineBox =
        script.endsInBox && script.inlineBoxes.contains(script.lastBoxAt);
    if (before < 0 && afterInlineBox) {
      script.addText(String.fromCharCode(WrapMarks.zeroWidth));
      _length++;
      return;
    }
    if (before < 0) return;
    final (first, _) = _edgeUnits(node);
    if (first < 0) return;
    final pair = String.fromCharCodes([before, first]);
    if (!LineBreakRules.mayBreakInside(pair)) {
      _join();
      return;
    }
    final spaced = before == 0x20 || before == WrapMarks.zeroWidth;
    if (spaced) return;
    script.addText(String.fromCharCode(WrapMarks.zeroWidth));
    _length++;
  }

  /// Keeps the text after an inline element set apart as a box with it,
  /// unless its own text ends where a line may break before the text that
  /// follows, as between the references of `[21][31]`: a space after it
  /// still breaks.
  void _glueAfter(int node) {
    final (_, last) = _edgeUnits(node);
    if (last < 0) return;
    final after = _unitAfter(node);
    final next = switch (after < 0) {
      true => 0x61,
      false => after,
    };
    final pair = String.fromCharCodes([last, next]);
    if (LineBreakRules.mayBreakInside(pair)) return;
    _join();
  }

  /// The first code unit of the text that follows [node] in its block, -1
  /// for none or for an element without text.
  int _unitAfter(int node) {
    var at = node;
    while (at != blockNode && at != DocumentArena.noNode) {
      final sibling = _arena.flatNextSibling(at);
      if (sibling == DocumentArena.noNode) {
        at = _arena.flatParent(at);
        continue;
      }
      if (_arena.tagAtom[sibling] != Atoms.text) {
        final (first, _) = _edgeUnits(sibling);
        return first;
      }
      final text = _arena.textOf(sibling);
      if (text.isNotEmpty) return text.codeUnitAt(0);
      at = sibling;
    }
    return -1;
  }

  /// Marks the wrap the text engine makes before an atomic inline box after
  /// another or after a word, so a line beside a float can end there.
  void _markBeforeBox() {
    if (!wrapMarks) return;
    final wraps = script.endsInBox || WrapMarks.startsWord(script.lastUnit);
    if (!wraps) return;
    script.addText(String.fromCharCode(WrapMarks.zeroWidth));
    _length++;
  }

  void _join() {
    script
      ..gluesBoxes = true
      ..addText('\u2060');
    _length++;
  }

  /// The first and last code units of the text [node] holds, -1 for none.
  (int, int) _edgeUnits(int node) {
    var first = -1;
    var last = -1;
    var cursor = _arena.flatFirstChild(node);
    while (cursor != DocumentArena.noNode && cursor != node) {
      if (_arena.tagAtom[cursor] == Atoms.text) {
        final text = _arena.textOf(cursor);
        if (text.isNotEmpty) {
          if (first < 0) first = text.codeUnitAt(0);
          last = text.codeUnitAt(text.length - 1);
        }
      }
      cursor = _nextInside(cursor, node);
    }
    return (first, last);
  }

  /// The node after [cursor] in tree order inside [root], or no node.
  int _nextInside(int cursor, int root) {
    final child = _arena.flatFirstChild(cursor);
    if (child != DocumentArena.noNode) return child;
    var at = cursor;
    while (at != root && at != DocumentArena.noNode) {
      final sibling = _arena.flatNextSibling(at);
      if (sibling != DocumentArena.noNode) return sibling;
      at = _arena.flatParent(at);
    }
    return DocumentArena.noNode;
  }

  /// An inline box set as a box of its own, raised or aligned, takes only
  /// its line height box in the line, as any inline box does: its vertical
  /// margins do nothing, and its padding and border are drawn around its
  /// text without making the line taller. Margins that take them back out
  /// leave the line inside it as its height on the line, the box standing
  /// where its text puts it.
  void _keepToLineHeight(int node, ComputedStyle style) {
    final store = engine.store;
    final metrics = BoxMetrics(style, width, engine.units);
    store.marginTop[node] = -(metrics.borderTop + metrics.paddingTop);
    store.marginBottom[node] = -(metrics.borderBottom + metrics.paddingBottom);
  }

  double? _baselineShift(int node, ComputedStyle style) =>
      BaselineShift.of(engine, node, style);

  /// The atomic boxes added so far packed into lines of [width] by their
  /// own widths alone: text only lengthens a line, so the lines of the
  /// paragraph are never higher up than these.
  var _packX = 0.0;
  var _packY = 0.0;
  var _packHeight = 0.0;

  /// The size the last box laid out exactly had, by its style, for boxes
  /// like it estimated further down.
  final Map<int, (double, double)> _sizeByStyle = {};

  /// Whether a box of this run was laid out while the pass held for its
  /// target.
  var _holdsTarget = false;

  /// Where the run starts on the page; never below where it really is.
  late final double _runTop = engine.deferral.flowY;

  void _addAtomic(
    int node,
    ComputedStyle style, {
    double shift = 0,
    bool inlineBox = false,
    bool glued = false,
  }) {
    if (_startsTail(node)) {
      _collapsed = true;
      _tailTop = _packY;
      _tailBox(node, style);
      return;
    }
    _flushPending();
    _wrapsBefore = false;
    _keepAroundAtomic(style);
    if (glued) _glueBefore(node);
    if (!glued && !inlineBox) _markBeforeBox();
    final store = engine.store;
    switch (mode) {
      case AtomicMode.layout:
        if (!_estimateAtomic(node, style)) {
          engine.block.layout(
            node,
            width,
            shrinkToFit: true,
            bfcRoot: true,
            containingHeight: engine.block.atomicContainingHeight(
              blockNode,
              style,
            ),
          );
          // A replaced box whose display is inline, such as an embed or an
          // object, is no inline box: all of it stands in the line.
          final inlineBoxed =
              style.display == Kw.inline &&
              engine.measureReplaced(node, style) == null;
          if (inlineBoxed) _keepToLineHeight(node, style);
          _sizeByStyle[engine.arena.styleId[node]] = (
            engine.width(node),
            engine.height(node),
          );
        }
      case AtomicMode.reuse:
        break;
      case AtomicMode.measure || AtomicMode.measureLeast:
        final widest = engine.intrinsic.maxContent(node);
        final narrowest = engine.intrinsic.minContent(node);
        // Only a box of its own can narrow: an inline element set apart to
        // be raised or aligned stays one piece in its line.
        final narrows = !inlineBox && shift == 0 && narrowest < widest;
        if (narrows) atomicsNarrow = true;
        final intrinsic = switch (mode == AtomicMode.measureLeast && narrows) {
          true => narrowest,
          false => widest,
        };
        final metrics = BoxMetrics(style, width, engine.units);
        script.pushUndecorated();
        script.addPlaceholder(
          intrinsic + metrics.marginWidth,
          engine.fontHeight(style),
          baselineOffset: engine.fontHeight(style),
        );
        script.pop();
        placeholders.add(node);
        _length++;
        _markAtomic(node);
        _keepAfterAtomic(style);
        return;
    }
    final boxWidth =
        engine.width(node) + store.marginLeft[node] + store.marginRight[node];
    final topMargin = engine.store.marginTop[node];
    final boxHeight =
        engine.height(node) + topMargin + engine.store.marginBottom[node];
    _pack(boxWidth, boxHeight);
    final baseline = _baselineOf(node, style);
    final offset =
        shift +
        switch (baseline.isNaN) {
          // The bottom margin edge stands on the baseline, so the margin
          // lifts the box and the line keeps its descent below.
          true => boxHeight,
          false => topMargin + baseline,
        };
    final picture = !_alignsCentrally && _isGeneratedPicture(node, style);
    final drops = engine.store.pictureDrops;
    final (align, raised) = switch (picture) {
      true => _placePicture(node, style, boxHeight, shift),
      false => _placeOnLine(
        node,
        style,
        boxHeight,
        onBaseline: switch (_alignsCentrally) {
          true => shift + _central(node, style, boxHeight, topMargin, baseline),
          false => offset,
        },
      ),
    };
    // A generated picture's placeholder is the line it stands on in its
    // inline box, which its line keeps; the picture stands that far below
    // the placeholder's top as the line's text box reaches above it.
    final extent = switch (picture) {
      true => _pictureExtent(style, boxHeight),
      false => (above: 0.0, below: 0.0),
    };
    if (picture) {
      drops[node] = extent.above;
    } else if (drops.isNotEmpty) {
      drops.remove(node);
    }
    script.pushUndecorated();
    script.addPlaceholder(
      boxWidth,
      boxHeight + extent.above + extent.below,
      baselineOffset: raised,
      align: align,
    );
    script.pop();
    placeholders.add(node);
    (_atomicAt ??= {})[node] = _length;
    _length++;
    _markAtomic(node);
    _keepAfterAtomic(style);
  }

  /// Whether [node] is a `::before` or `::after` showing a picture: an
  /// inline box in Chrome, the picture on the baseline of the line inside
  /// it, laid out as a span of its style holding the picture is.
  bool _isGeneratedPicture(int node, ComputedStyle style) =>
      ContentImage.urlOf(_arena, node, style) != null;

  /// Where the generated picture [node], [height] tall, stands on the line,
  /// as [_placeOnLine] gives it, raised by [shift]: the line inside its
  /// inline box, the box's own text box and the picture on its baseline,
  /// aligned by the box's `vertical-align`, the picture's top below that
  /// line's top by as much as the text box reaches above it.
  (LineAlign, double) _placePicture(
    int node,
    ComputedStyle style,
    double height,
    double shift,
  ) {
    final extent = _pictureExtent(style, height);
    return _placeOnLine(
      node,
      style,
      height + extent.above + extent.below,
      onBaseline: shift + height + extent.above,
    );
  }

  /// How far the line of a generated picture [height] tall reaches above
  /// its top and below its bottom: the text box of [style] standing on the
  /// same baseline as the picture.
  ({double above, double below}) _pictureExtent(
    ComputedStyle style,
    double height,
  ) {
    final box = engine.text.freshBoxes.box(style);
    return (
      above: math.max(0.0, box.ascent - height),
      below: box.descent,
    );
  }

  /// Where an atomic box [boxHeight] tall with its margins stands on the
  /// line by its `vertical-align`: how the text engine aligns it and how far
  /// above that its top stands, [onBaseline] above the baseline when the
  /// keyword leaves it on the baseline, raised or lowered.
  (LineAlign, double) _placeOnLine(
    int node,
    ComputedStyle style,
    double boxHeight, {
    required double onBaseline,
  }) {
    final root = script.root;
    return switch (style.keywordOf(Prop.verticalAlign)) {
      Kw.middle => (LineAlign.baseline, _middle(node, boxHeight)),
      // The top of the box at the top of the parent's text, or its bottom
      // at the bottom of it.
      Kw.textTop => (LineAlign.baseline, _parentFont(node).ascent),
      Kw.textBottom => (
        LineAlign.baseline,
        boxHeight - _parentFont(node).descent,
      ),
      // Against the line box once the rest of the line is known; the text
      // engine is told where that is on a line of the root box alone.
      Kw.top => (LineAlign.lineTop, math.min(boxHeight, root.ascent)),
      Kw.bottom => (
        LineAlign.lineBottom,
        math.max(0.0, boxHeight - root.descent),
      ),
      _ => (LineAlign.baseline, onBaseline),
    };
  }

  /// Whether boxes on the lines align on the central baseline, as in
  /// vertical lines whose glyphs are not all turned with the line.
  late final bool _alignsCentrally =
      _writesVertically && UprightText.inStyle(engine.style(blockNode));

  /// How far above the alphabetic baseline the top of the atomic box
  /// [node], [height] tall with its margins, stands when its central
  /// baseline meets the block's, halfway between the ascent and descent of
  /// each font, as every box around it is centred there too: the middle of
  /// its margin box when it has no line, as for a replaced box, or the
  /// central baseline of its line.
  double _central(
    int node,
    ComputedStyle style,
    double height,
    double topMargin,
    double baseline,
  ) {
    // Boxes around it are centred on the block's central baseline too.
    final boxes = engine.text.freshBoxes;
    final above = boxes.centralLift(engine.style(blockNode));
    if (baseline.isNaN) return height / 2 + above;
    var line = baseline - boxes.centralLift(style);
    // What the box holds is mirrored across its content box when it writes
    // `vertical-lr`, which puts its last line at the other end.
    if (engine.writing.mirrorsContent(node)) {
      final (top, bottom) = engine.contentSpan(node);
      // Its glyphs are flipped within the band of that line as well, so the
      // middle of the line's band, not its own, is what the box mirrors.
      final run = engine.store.runs[node]?.last;
      final band = switch (run) {
        final held? => engine.flippedLines.bandsOf(held).last,
        null => (line, line),
      };
      line = top + bottom - (band.$1 + band.$2) + line;
    }
    return topMargin + line + above;
  }

  /// Where the atomic box [node] stands on the line, from its border box
  /// top, or NaN for its bottom margin edge: an inline block on the last
  /// line in its flow, unless it clips its overflow (a button, a field or a
  /// select still stands on its text, as in Chrome); other boxes on their
  /// first.
  double _baselineOf(int node, ComputedStyle style) {
    final store = engine.store;
    if (_writesOtherMode(node)) return double.nan;
    // A picture that did not load and whose height follows its proportions
    // is the box of its fallback, as Chrome lays it out (one that shows
    // nothing at all is not): it stands on what that holds, not on its
    // bottom edge, so the line keeps no descent below it.
    if (_arena.tagAtom[node] == Atoms.img &&
        style.isAuto(Prop.height) &&
        !BrokenAlt.givesSize(_arena, node, Atoms.height, style: style) &&
        engine.height(node) > 0 &&
        engine.replaced.isBroken(node)) {
      final metrics = BoxMetrics(style, width, engine.units);
      final above = metrics.borderTop + metrics.paddingTop;
      if (BrokenAlt.textOf(engine, node).isNotEmpty) {
        return above + engine.text.freshBoxes.box(style).ascent;
      }
      return above + _iconBoxBaseline(node, style, metrics);
    }
    if (style.display != Kw.inlineBlock) return store.baseline[node];
    final control = switch (_arena.tagAtom[node]) {
      Atoms.button || Atoms.input || Atoms.select => true,
      _ => false,
    };
    // One that scrolls or hides its overflow stands on its bottom margin
    // edge; `overflow: clip` keeps its last line's baseline, as in Chrome.
    if (style.isScrollContainer && !control) return double.nan;
    return store.lastBaseline[node];
  }

  /// Where the fallback of the picture [node], which did not load and has
  /// no `alt` text, puts the baseline below the top of its content: Chrome
  /// holds the broken-image icon in a box of a 1px border and 1px padding
  /// that clips, so it stands on that box's bottom, cut to the content
  /// height a max-height allows. A min-height that lets the picture be
  /// shorter than that box does not cut it: the box overflows the picture
  /// and the baseline stays below it, as in Chrome. A picture narrower than
  /// the icon and its offset (its specified width, the border box under
  /// `border-box`) shows no icon, so nothing stands below the top of its
  /// content.
  double _iconBoxBaseline(int node, ComputedStyle style, BoxMetrics metrics) {
    final specifiedWidth = switch (style.sizesBorderBox) {
      true => engine.width(node),
      false => engine.width(node) - metrics.extraWidth,
    };
    if (specifiedWidth < BrokenAlt.iconWithOffset) return 0;
    final content = engine.height(node) - metrics.extraHeight;
    final limit = switch (style.kindOf(Prop.maxHeight)) {
      ValueKind.length when style.percentOf(Prop.maxHeight) == 0 =>
        switch (style.sizesBorderBox) {
          true => style.pxOf(Prop.maxHeight) - metrics.extraHeight,
          false => style.pxOf(Prop.maxHeight),
        },
      // A percentage the line cannot resolve leaves the box as laid out.
      ValueKind.length => content,
      _ => double.infinity,
    };
    return math.min(BrokenAlt.iconBox, math.max(0.0, limit));
  }

  /// Whether the box [node] writes in another vertical mode than the block it
  /// stands in. Its lines are not those of the line it stands on, so it has
  /// no baseline to meet theirs: its middle meets the central baseline of an
  /// upright line, and its margin edge below stands on the baseline of a
  /// sideways one.
  bool _writesOtherMode(int node) {
    final childMode = engine.styles.styleOf(node).writingMode;
    final blockMode = engine.styles.styleOf(blockNode).writingMode;
    return childMode != Kw.horizontalTb &&
        blockMode != Kw.horizontalTb &&
        childMode != blockMode;
  }

  /// The style of the box [node] sits in.
  ComputedStyle _parentStyle(int node) {
    final parent = _arena.flatParent(node);
    return switch (parent == DocumentArena.noNode) {
      true => engine.style(node),
      false => engine.style(parent),
    };
  }

  /// The rounded font of the box [node] sits in.
  RoundedFont _parentFont(int node) =>
      engine.text.freshBoxes.font(_parentStyle(node));

  /// How far above the baseline the top of a box [height] tall stands when
  /// `vertical-align: middle` puts its middle half the parent's x-height
  /// above the baseline, that half rounded to a sixty-fourth as Chrome
  /// does.
  double _middle(int node, double height) =>
      height / 2 +
      engine.units.round(engine.text.xHeight(_parentStyle(node)) / 2);

  /// A placeholder that stands for whole lines [height] tall: against the
  /// top of its line, which it makes as tall as itself.
  void _addLine(double height) {
    script.addPlaceholder(
      width,
      height,
      baselineOffset: math.min(height, script.root.ascent),
      align: LineAlign.lineTop,
    );
  }

  /// Estimates the atomic box [node] instead of laying it out when the line
  /// it goes on starts below the part of the page being laid out: as big as
  /// the last box of its style, or from its text. A page of thousands of
  /// inline blocks then lays out only those near the view.
  bool _estimateAtomic(int node, ComputedStyle style) {
    final deferral = engine.deferral;
    // Boxes estimated on the line of a box a script measures would move
    // it, so a run that holds the target of the pass is laid out whole.
    if (deferral.holdsForTarget) _holdsTarget = true;
    if (_holdsTarget || !deferral.mayEstimateAt(_runTop + _packY)) {
      return false;
    }
    final like = _sizeByStyle[engine.arena.styleId[node]];
    return deferral.estimate(
      node,
      style,
      width,
      like?.$1,
      likeHeight: like?.$2,
    );
  }

  /// Whether the atomic box [node] begins the boxes left out: its line is
  /// a screen past the part of the page being laid out, so a pass that
  /// extends it does not build a paragraph of every box on the page.
  bool _startsTail(int node) {
    if (mode == AtomicMode.reuse) return node == collapseFrom;
    if (mode != AtomicMode.layout || _holdsTarget) return false;
    final deferral = engine.deferral;
    final far = deferral.limit + engine.viewportHeight;
    if (deferral.keeps(node)) return false;
    return deferral.mayEstimateAt(_runTop + _packY) && _runTop + _packY > far;
  }

  /// Leaves [node] and the atomic boxes inside it out of the paragraph.
  void _addToTail(int node) {
    if (!_arena.isElement(node)) return;
    final style = engine.style(node);
    if (style.isDisplayNone || style.isOutOfFlow || style.isFloat) return;
    if (_arena.tagAtom[node] == Atoms.br) return;
    if (_isAtomic(node, style)) {
      _tailBox(node, style);
      return;
    }
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      _addToTail(child);
      child = _arena.flatNextSibling(child);
    }
  }

  /// Estimates the atomic box [node] left out of the paragraph, or lays it
  /// out when it holds a box placed against something outside it, and packs
  /// it into the lines the placeholder for the tail stands for.
  void _tailBox(int node, ComputedStyle style) {
    if (mode == AtomicMode.layout && !_estimateAtomic(node, style)) {
      engine.block.layout(
        node,
        width,
        shrinkToFit: true,
        bfcRoot: true,
        containingHeight: engine.block.atomicContainingHeight(blockNode, style),
      );
    }
    final store = engine.store;
    _pack(
      engine.width(node) + store.marginLeft[node] + store.marginRight[node],
      engine.height(node) + store.marginTop[node] + store.marginBottom[node],
    );
    tailNodes.add(node);
  }

  void _pack(double boxWidth, double boxHeight) {
    if (_packX > 0 && _packX + boxWidth > width) {
      _packY += _packHeight;
      _packX = 0;
      _packHeight = 0;
    }
    _packX += boxWidth;
    if (boxHeight > _packHeight) _packHeight = boxHeight;
  }

  void _markContent() {
    hasContent = true;
    _atLineStart = false;
    _afterSpace = false;
    _previousChar = _letter;
  }

  /// Marks the atomic box [node] written: the text after an empty one, such
  /// as an image, starts a word, as Chrome reads a space before it where no
  /// text stands before; the text after one that holds something runs on
  /// from that box's own text, which Chrome reads.
  void _markAtomic(int node) {
    _markContent();
    if (_arena.firstChildIdx[node] == DocumentArena.noNode) {
      _previousChar = 0x20;
    }
  }

  /// Whether spaces must be non-breaking: a no-wrap span inside a block that
  /// wraps. A block that is itself no-wrap is laid out wide enough instead.
  bool _needsNbsp(int whiteSpace) {
    if (!_keepsLines(whiteSpace)) return false;
    return !blockNoWrap;
  }

  /// Whether the block's lines never wrap: its own text does not, and no
  /// inline box in it sets its text back to a white-space that wraps. A
  /// block that holds one wraps there, and its own text is kept whole as a
  /// no-wrap span's is.
  late final bool blockNoWrap;

  static bool _keepsLines(int whiteSpace) =>
      whiteSpace == Kw.pre || whiteSpace == Kw.nowrap;

  /// Whether an inline box among [nodes], or in one, has a white-space that
  /// wraps and holds text. Atomic boxes lay out their own lines, and floats
  /// and out-of-flow boxes stand on none.
  static bool holdsWrappingText(LayoutEngine engine, List<int> nodes) {
    final arena = engine.arena;
    bool holds(int node, bool wraps) {
      if (arena.tagAtom[node] == Atoms.text) {
        return wraps && arena.textOf(node).isNotEmpty;
      }
      if (!arena.isElement(node)) return false;
      final style = engine.style(node);
      if (style.isDisplayNone || style.isOutOfFlow || style.isFloat) {
        return false;
      }
      if (_atomicIn(engine, node, style)) return false;
      final inside = !_keepsLines(style.whiteSpace);
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (holds(child, inside)) return true;
        child = arena.flatNextSibling(child);
      }
      return false;
    }

    for (final node in nodes) {
      if (holds(node, false)) return true;
    }
    return false;
  }

  /// Where the pending line breaks were last written, and how many code
  /// units they took.
  var _breaksAt = -1;

  /// The text node the first of the pending breaks was kept from.
  var _breaksOwner = DocumentArena.noNode;

  /// The style of the box the first of the pending breaks stands in.
  ComputedStyle? _breaksStyle;

  /// Writes the pending breaks [text] in the style of the box they stand
  /// in, which may have closed before the text that flushes them: a `<br>`
  /// before a `<font>` ends its line in the font of the box around it, as
  /// Chrome measures the empty line it leaves.
  void _emitBreaks(String text) {
    final own = _breaksStyle;
    final elsewhere =
        own != null &&
        !identical(own, _boxStyle) &&
        !(_isBlockText(_breaksOwner) &&
            identical(own, engine.style(_breaksOwner)));
    if (elsewhere) script.pushStyle(own);
    _emitRaw(text);
    if (elsewhere) script.pop();
  }

  var _breaksLength = 0;

  /// Whether [node] is text of the block's own, which stands in the block's
  /// style on its lines already: the block may be laid out in a copy of
  /// that style (a table cell whose borders collapse is), and written again
  /// as a box, its text would take the block's `vertical-align` as an inline
  /// box's.
  bool _isBlockText(int node) =>
      node != DocumentArena.noNode && _arena.flatParent(node) == blockNode;

  void _flushPending() {
    if (_pendingBreaks > 0) {
      _boxesBeforeSpace.clear();
      _breaksAt = _length;
      _breaksLength = _pendingBreaks * 2 - 1;
      _emitBreaks(_lineBreaks(_pendingBreaks));
      _pendingBreaks = 0;
      _atLineStart = true;
      _afterSpace = false;
      _previousChar = 0x0A;
      _pendingSpace = false;
      if (breakIndent != 0) _indentBy(breakIndent);
      return;
    }
    if (!_pendingSpace) {
      _boxesBeforeSpace.clear();
      return;
    }
    _pendingSpace = false;
    if (_atLineStart) {
      _boxesBeforeSpace.clear();
      return;
    }
    _afterSpace = true;
    final at = _length;
    // The space is of the text it came from: one between two elements of
    // a no-wrap box breaks no more than the text inside them.
    final owner = _pendingOwner;
    final whiteSpace = switch (owner == DocumentArena.noNode) {
      true => _blockStyle.whiteSpace,
      false => engine.style(owner).whiteSpace,
    };
    _emitSpace(switch (_needsNbsp(whiteSpace) && !_pendingWraps) {
      true => '\u00A0',
      false => ' ',
    }, _boxStyle);
    _placeAfterSpace(at);
  }

  /// Moves the empty boxes met while the space now written at [at] waited
  /// to after it, where Chrome has them.
  void _placeAfterSpace(int at) {
    for (final index in _boxesBeforeSpace) {
      final box = boxes[index];
      if (box.start != at || box.end != at) continue;
      boxes[index] = InlineBoxRange(box.node, _length, _length);
    }
    _boxesBeforeSpace.clear();
  }

  /// Writes the pending space [char] in the font of the text that owns it,
  /// and in the inline boxes of that text that closed before it was written,
  /// as Chrome does, wherever [inBox] is the style text is being added in.
  void _emitSpace(String char, ComputedStyle inBox) {
    final owner = _pendingOwner;
    _pendingOwner = DocumentArena.noNode;
    if (owner == DocumentArena.noNode) {
      _emitRaw(char);
      return;
    }
    final ownerStyle = engine.style(owner);
    final elsewhere = !identical(ownerStyle, inBox) && !_isBlockText(owner);
    if (elsewhere) script.pushStyle(ownerStyle);
    final at = _length;
    _emitRaw(char);
    if (elsewhere) script.pop();
    _closedBoxesTake(owner, at);
  }

  /// Extends the inline boxes of [owner] that closed at [at] over the space
  /// written there.
  void _closedBoxesTake(int owner, int at) {
    for (var index = boxes.length - 1; index >= 0; index--) {
      final box = boxes[index];
      if (box.end != at) {
        if (box.end < at) break;
        continue;
      }
      if (!_isAncestor(box.node, owner)) continue;
      boxes[index] = InlineBoxRange(box.node, box.start, at + 1);
    }
  }

  bool _isAncestor(int ancestor, int node) {
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode) {
      if (cursor == ancestor) return true;
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// [count] line breaks where every empty line in between holds a zero-width
  /// space, so it is as tall as a line of text and not as tall as the image
  /// above it.
  /// The side two `clear` keywords clear together.
  static int _bothClears(int a, int b) => switch ((a, b)) {
    (Kw.none, _) => b,
    (_, Kw.none) => a,
    _ when a == b => a,
    _ => Kw.both,
  };

  static String _lineBreaks(int count) {
    final out = StringBuffer('\n');
    for (var index = 1; index < count; index++) {
      out.write('\u200B\n');
    }
    return out.toString();
  }

  /// [count] empty lines after the last line of content.
  static String _emptyLines(int count) {
    final out = StringBuffer();
    for (var index = 0; index < count; index++) {
      out.write('\n\u200B');
    }
    return out.toString();
  }

  void _emitRaw(String text) {
    if (text.isEmpty) return;
    _writeText(text);
  }

  /// Writes [text], with the edges of the cloned boxes it is in around each
  /// place a line starts in it, and returns it as the paragraph holds it,
  /// an object replacement character for each edge.
  String _writeText(String text) {
    if (!cloned.isActive) {
      script.addText(text);
      _length += text.length;
      return text;
    }
    final origin = _length - cloned.shift;
    final shown = StringBuffer();
    var from = 0;
    void write(int end) {
      if (end <= from) return;
      final piece = text.substring(from, end);
      script.addText(piece);
      _length += piece.length;
      shown.write(piece);
      from = end;
    }

    void room((ComputedStyle, double) edge) {
      final (style, across) = edge;
      if (!script.addRoom(style, across, glued: true, edge: true)) return;
      cloned.written.add(_length);
      _length++;
      shown.write('\uFFFC');
    }

    for (var index = 0; index <= text.length; index++) {
      if (!cloned.breaks.contains(origin + index)) continue;
      // The line starts after a space or a line break, which ends the line
      // before it: the start goes after that, glued to the text it starts.
      final before = index - 1;
      final endsAtSpace =
          before >= from &&
          (text.codeUnitAt(before) == 0x20 || text.codeUnitAt(before) == 0x0A);
      if (endsAtSpace) {
        write(index);
        cloned.starts.forEach(room);
        continue;
      }
      if (index == 0 || index == text.length) continue;
      write(index);
      script.addText('\u200B');
      cloned.written.add(_length);
      _length++;
      shown.write('\u200B');
      cloned.starts.forEach(room);
    }
    write(text.length);
    return shown.toString();
  }

  void _addText(int node) {
    final style = engine.style(node);
    final raw = engine.laidText(node);
    if (raw.isEmpty) return;
    _textNode = node;
    // The room after a forced break stands before the text, outside it.
    final indentsAfterBreak =
        breakIndent != 0 && _pendingBreaks > 0 && _holdsWords(raw);
    if (indentsAfterBreak) _flushPending();
    final whiteSpace = style.whiteSpace;
    final preserveSpaces =
        whiteSpace == Kw.pre ||
        whiteSpace == Kw.preWrap ||
        whiteSpace == Kw.breakSpaces;
    final preserveBreaks = preserveSpaces || whiteSpace == Kw.preLine;
    final noBreak = _needsNbsp(whiteSpace);
    final spaceChar = switch (noBreak) {
      true => '\u00A0',
      false => ' ',
    };

    // The widths of a paragraph that is measured are read from the text
    // engine, which finds a word to be the text between spaces, so the
    // spaces of `break-spaces` text stay as they are there and the
    // paragraph is not the layout's.
    final measuring =
        mode == AtomicMode.measure || mode == AtomicMode.measureLeast;
    final measuresPlain = whiteSpace == Kw.breakSpaces && measuring;
    if (measuresPlain) {
      breaksOnlyInMinimum = true;
      measuresSpaces = true;
    }
    final caps = style.fontVariantCaps;
    final hasTabs = preserveSpaces && caps == Kw.normal && raw.contains('\t');
    if (hasTabs && !_writesVertically) {
      _addTabbed(node, style, raw, spaceChar, measuresPlain: measuresPlain);
      return;
    }
    // Whether a space the text before ended in waits to be written before
    // this text's first character, read before this text's own spaces wait.
    final startsWithSpace = _isCollapsibleSpace(raw.codeUnitAt(0));
    final waitsBefore = _pendingSpace || _pendingBreaks > 0;
    final afterPendingSpace =
        _pendingSpace &&
        _pendingBreaks == 0 &&
        !_atLineStart &&
        !startsWithSpace;
    final out = StringBuffer();
    switch (preserveBreaks) {
      case true:
        _keepBreaksInto(
          out,
          raw,
          spaceChar,
          switch (measuresPlain) {
            true => spaceChar,
            false => PreservedSpace.spaceFor(whiteSpace, spaceChar),
          },
          preserveSpaces: preserveSpaces,
        );
      case false:
        _collapseInto(out, raw, spaceChar);
    }
    var text = out.toString();
    if (text.isEmpty) {
      // White space alone that the space waiting to be written belongs to
      // holds that space where it is written, as Chrome lists its rect: an
      // empty slice there lets its rects take the space after it.
      final ownsSpace = _pendingSpace && _pendingOwner == node && !_atLineStart;
      if (ownsSpace) spans.add(InlineSpan(node, _length, _length));
      _noteLastChar(raw, text);
      return;
    }
    text = _transform(text, style.textTransform, node);
    _noteLastChar(raw, text);
    text = _detachedSelector(text);
    // A space the text before ends in, before a mark a line wraps before
    // in Chrome, lets the line wrap as one within the text does
    // (LineBreakRules.markSpaceWraps).
    final wrapsAfterSpace =
        whiteSpace == Kw.normal &&
        afterPendingSpace &&
        !LineBreakRules.breaksAll(style) &&
        LineBreakRules.wrapsBefore(text.codeUnitAt(0));
    if (wrapsAfterSpace) text = '\u200B$text';
    // The text before ends in a character Chrome keeps with this text's
    // first, or wraps after, otherwise than the text engine: its mark
    // stands between the two texts (LineBreakRules.markPairs).
    final touches =
        !waitsBefore && !startsWithSpace && !LineBreakRules.breaksAll(style);
    if (touches) {
      final mark = LineBreakRules.markAfter(
        script.unitBeforeLast,
        script.lastUnit,
        text.codeUnitAt(0),
      );
      if (mark != 0) {
        script.addText(String.fromCharCode(mark));
        _length++;
      }
      // The text engine wraps between an atomic inline and a word after it;
      // marked, a line beside a float can end there too.
      final wrapsAfterBox =
          mark == 0 &&
          wrapMarks &&
          script.endsInBox &&
          WrapMarks.startsWord(text.codeUnitAt(0));
      if (wrapsAfterBox) {
        script.addText(String.fromCharCode(WrapMarks.zeroWidth));
        _length++;
      }
    }
    _keepPendingBreak();
    if (_joinPending) {
      // The text before ended in a joiner for this text's first letter;
      // one stands before that letter in this text's run too.
      script.addText(String.fromCharCode(ArabicJoining.zeroWidthJoiner));
      _length++;
      _joinPending = false;
    }
    final begin = _length;
    switch (caps == Kw.normal) {
      case true:
        text = _withBreaks(text, style);
        final marksWraps =
            wrapMarks &&
            !preserveSpaces &&
            !_writesVertically &&
            style.keywordOf(Prop.wordBreak) == Kw.normal;
        if (marksWraps) text = WrapMarks.marked(text);
        text = _onFirstLine(text, begin, style, _arena.flatParent(node));
        final indentsLines =
            breakIndent != 0 &&
            preserveSpaces &&
            whiteSpace != Kw.breakSpaces &&
            text.contains('\n');
        if (_writesVertically && UprightText.inStyle(style)) {
          _addVertical(text, style);
        } else if (indentsLines) {
          text = _addIndentedLines(text);
        } else {
          text = _writeText(text);
        }
      case false:
        _addSmallCaps(text, style, allLetters: caps == Kw.allSmallCaps);
    }
    final shown = switch (caps == Kw.normal) {
      true => text,
      false => '',
    };
    final joins = caps == Kw.normal && _joinsAcross(node, text);
    spans.add(
      InlineSpan(
        node,
        begin,
        _length,
        text: shown,
        rooms: cloned.roomsSince(begin),
        joinedAfter: joins,
      ),
    );
    hasContent = true;
    if (joins) {
      script.addText(String.fromCharCode(ArabicJoining.zeroWidthJoiner));
      _length++;
      _joinPending = true;
    }
  }

  /// Whether a joiner ends the text written last, for the first letter of
  /// the text after it.
  var _joinPending = false;

  /// Whether [text], the text of [node] just written, ends in an Arabic
  /// letter that joins the first letter of the next text, across the edges
  /// of inline elements between them: the text engine shapes each font run
  /// alone, and the room of a margin, border or padding parts the runs, so
  /// a joiner on either side of the edge keeps the two letters joined, as
  /// Chrome shapes them with the text around them whatever room stands
  /// between.
  bool _joinsAcross(int node, String text) {
    if (_pendingSpace || _pendingBreaks > 0 || _writesVertically) return false;
    if (!ArabicJoining.joinsNext(text)) return false;
    final arena = engine.arena;
    var cursor = node;
    var roomBetween = false;
    for (var step = 0; step < 8; step++) {
      var next = _nextInside(cursor, blockNode);
      if (next == DocumentArena.noNode) return false;
      var up = arena.flatParent(cursor);
      while (up != DocumentArena.noNode && up != blockNode) {
        if (_isAncestor(up, next)) break;
        if (engine.style(up).display != Kw.inline) return false;
        roomBetween = roomBetween || _edgeRoom(up, start: false) > 0;
        up = arena.flatParent(up);
      }
      if (arena.tagAtom[next] == Atoms.text) {
        final after = engine.laidText(next);
        if (after.isEmpty) {
          cursor = next;
          continue;
        }
        return ArabicJoining.joinsPrevious(after) &&
            (roomBetween ||
                _shapedApart(engine.style(node), engine.style(next)));
      }
      if (!arena.isElement(next)) return false;
      if (engine.style(next).display != Kw.inline) return false;
      roomBetween = roomBetween || _edgeRoom(next, start: true) > 0;
      cursor = next;
    }
    return false;
  }

  /// The room the [start] or end edge of the inline [node] takes, its
  /// margin, border and padding on that side as the box reads.
  double _edgeRoom(int node, {required bool start}) {
    final style = engine.style(node);
    final metrics = BoxMetrics(style, width, engine.units);
    final readsRight = style.keywordOf(Prop.direction) == Kw.rtl;
    return switch (start == readsRight) {
      true => metrics.marginRight + metrics.borderRight + metrics.paddingRight,
      false => metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft,
    };
  }

  /// Whether texts in [one] and [other] are shaped apart, in fonts or
  /// spacings that differ: the text engine shapes texts that agree in them
  /// as one, their letters joined already.
  static bool _shapedApart(ComputedStyle one, ComputedStyle other) =>
      one.fontFamilyAtom != other.fontFamilyAtom ||
      one.fontSize != other.fontSize ||
      one.fontWeight != other.fontWeight ||
      one.isItalic != other.isItalic ||
      one.letterSpacing != other.letterSpacing ||
      one.wordSpacing != other.wordSpacing ||
      one.rawAtom(Prop.fontFeatureSettings) !=
          other.rawAtom(Prop.fontFeatureSettings) ||
      one.rawAtom(Prop.fontVariationSettings) !=
          other.rawAtom(Prop.fontVariationSettings);

  /// Writes preserved [text] with the `text-indent` of `each-line` before
  /// each line a newline in it starts, as a `<br>` has it, and returns the
  /// text as the paragraph holds it, a replacement character for each
  /// indent.
  String _addIndentedLines(String text) {
    final shown = StringBuffer();
    var from = 0;
    while (from < text.length) {
      final at = text.indexOf('\n', from);
      final end = switch (at < 0) {
        true => text.length,
        false => at + 1,
      };
      final line = text.substring(from, end);
      script.addText(line);
      _length += line.length;
      shown.write(line);
      from = end;
      if (at < 0 || from >= text.length) break;
      script.addIndent(breakIndent);
      placeholders.add(-1);
      _length++;
      shown.write('\uFFFC');
    }
    return shown.toString();
  }

  /// Writes the preserved text [raw] of [node], whose tabs each stand for a
  /// stop, as a spacer that takes the room to the next tab stop, which
  /// depends on how far along its line the tab is. The text between tabs is
  /// written as any text is.
  void _addTabbed(
    int node,
    ComputedStyle style,
    String raw,
    String spaceChar, {
    required bool measuresPlain,
  }) {
    final whiteSpace = style.whiteSpace;
    final begin = _length;
    final shown = StringBuffer();
    var from = 0;
    while (from <= raw.length) {
      final tab = raw.indexOf('\t', from);
      final end = switch (tab < 0) {
        true => raw.length,
        false => tab,
      };
      if (end > from) {
        final out = StringBuffer();
        _keepBreaksInto(
          out,
          raw.substring(from, end),
          spaceChar,
          switch (measuresPlain) {
            true => spaceChar,
            false => PreservedSpace.spaceFor(whiteSpace, spaceChar),
          },
          preserveSpaces: true,
        );
        final transformed = _transform(
          out.toString(),
          style.textTransform,
          node,
        );
        _noteLastChar('', transformed);
        final text = _withBreaks(transformed, style);
        script.addText(text);
        _length += text.length;
        shown.write(text);
      }
      if (tab < 0) break;
      _addTab(style, spaceChar);
      _previousChar = 0x09;
      shown.write('\t');
      from = tab + 1;
    }
    spans.add(InlineSpan(node, begin, _length, text: shown.toString()));
    hasContent = true;
  }

  /// Writes a tab: room as far as the next multiple of the tab size from the
  /// start of the line, as the line is so far, but at least half a space,
  /// as Chrome has it.
  void _addTab(ComputedStyle style, String spaceChar) {
    final pending = StringBuffer();
    _takePending(pending, spaceChar);
    _emitRaw(pending.toString());
    _atLineStart = false;
    _afterSpace = false;
    final space =
        engine.text.spaceAdvance(style) +
        style.letterSpacing +
        style.wordSpacing;
    final stops = TabStops(style.tabWidth(space), space);
    final width = stops.reach(script.widthOfLastLine());
    // Where lines wrap a tab goes on a line as far as it does not fit: in
    // text that hangs its spaces it hangs too, as a space the text engine
    // hangs, and in text that does not, which is `break-spaces`, it wraps
    // with the word before it, as a space does there.
    final whiteSpace = style.whiteSpace;
    final wraps = whiteSpace == Kw.preWrap || whiteSpace == Kw.breakSpaces;
    if (wraps && style.decorationLine == 0) {
      // Spaces of `break-spaces` text are no-break spaces that a line may
      // end after, which a zero-width space is written for.
      final noBreak = whiteSpace == Kw.breakSpaces;
      if (script.addRoom(style, width, glued: noBreak, tab: stops)) {
        _length++;
        if (!noBreak) return;
        script.addText('\u200B');
        _length++;
        return;
      }
    }
    script.addTab(width, stops);
    placeholders.add(-1);
    _length++;
    if (whiteSpace != Kw.breakSpaces) return;
    script.addText('\u200B');
    _length++;
  }

  /// Writes [raw] to [out] with its white space collapsed, a word at a time:
  /// a run of white space becomes one pending space, written only before
  /// the next word and never at the start of a line.
  void _collapseInto(StringBuffer out, String raw, String spaceChar) {
    final length = raw.length;
    if (spaceChar == ' ' && _singleSpaced(raw)) {
      _wrapsBefore = true;
      _addSingleSpaced(out, raw);
      return;
    }
    var index = 0;
    while (index < length) {
      final unit = raw.codeUnitAt(index);
      if (unit == 0x0D) {
        index++;
        continue;
      }
      if (_isCollapsible(unit)) {
        if (!_afterSpace) _startPending();
        index++;
        continue;
      }
      var end = index + 1;
      while (end < length) {
        final next = raw.codeUnitAt(end);
        if (next == 0x0D || _isCollapsible(next)) break;
        end++;
      }
      _takePending(out, spaceChar);
      _atLineStart = false;
      _afterSpace = false;
      out.write(switch (index == 0 && end == length) {
        true => raw,
        false => raw.substring(index, end),
      });
      index = end;
    }
  }

  /// Writes [raw] to [out] keeping its line breaks, and its spaces too with
  /// [preserveSpaces].
  void _keepBreaksInto(
    StringBuffer out,
    String raw,
    String spaceChar,
    String keptSpace, {
    required bool preserveSpaces,
  }) {
    for (var index = 0; index < raw.length; index++) {
      final unit = raw.codeUnitAt(index);
      if (unit == 0x0D) continue;
      if (unit == 0x0A) {
        _pendingSpace = false;
        if (_pendingBreaks == 0) {
          _breaksOwner = _textNode;
          _breaksStyle = engine.style(_textNode);
        }
        _pendingBreaks++;
        continue;
      }
      if (_isCollapsible(unit) && !preserveSpaces) {
        if (!_afterSpace) _startPending();
        continue;
      }
      _takePending(out, spaceChar);
      _atLineStart = false;
      _afterSpace = false;
      switch (unit) {
        case 0x09:
          out.write(keptSpace * 8);
        case 0x20:
          out.write(keptSpace);
        default:
          out.writeCharCode(unit);
      }
    }
  }

  /// Whether [raw] holds no white space but single spaces, the usual text
  /// of a page, which collapses to itself.
  static bool _singleSpaced(String raw) {
    var previous = 0;
    for (var index = 0; index < raw.length; index++) {
      final unit = raw.codeUnitAt(index);
      if (unit == 0x0D || unit == 0x09 || unit == 0x0A || unit == 0x0C) {
        return false;
      }
      if (unit == 0x20 && previous == 0x20) return false;
      previous = unit;
    }
    return true;
  }

  /// Writes single-spaced [raw] whole, as [_collapseInto] would word by word:
  /// a space at either end becomes the pending space.
  void _addSingleSpaced(StringBuffer out, String raw) {
    var start = 0;
    var end = raw.length;
    if (raw.codeUnitAt(0) == 0x20) {
      if (!_afterSpace) _startPending();
      start = 1;
    }
    if (end <= start) return;
    final trailing = raw.codeUnitAt(end - 1) == 0x20;
    if (trailing) end--;
    if (end > start) {
      _takePending(out, ' ');
      _atLineStart = false;
      _afterSpace = false;
      out.write(switch (start == 0 && end == raw.length) {
        true => raw,
        false => raw.substring(start, end),
      });
    }
    if (trailing && !_afterSpace) _startPending();
  }

  /// Whether [raw] holds anything but white space that may collapse.
  static bool _holdsWords(String raw) {
    for (var index = 0; index < raw.length; index++) {
      if (!_isCollapsible(raw.codeUnitAt(index)) &&
          raw.codeUnitAt(index) != 0x0D) {
        return true;
      }
    }
    return false;
  }

  static bool _isCollapsible(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;

  /// Whether the block's lines run vertically, laid out turned.
  late final bool _writesVertically =
      engine.writing.inUse && engine.writing.laysOutTurned(blockNode);

  /// Writes [text] of vertical lines: what lies on its side as it is, and
  /// what stands upright to be drawn afterwards, as [UprightGlyphs] does: a
  /// stretch of CJK glyphs, which advance an em down the line as they do
  /// across, as text pushed unseen, and any other upright glyph as room of
  /// its upright advance.
  void _addVertical(String text, ComputedStyle style) {
    if (style.keywordOf(Prop.textCombineUpright) == Kw.all) {
      _addCombined(text, style);
      return;
    }
    final all = UprightText.allUpright(style);
    final upright = engine.text.upright;
    var from = 0;
    var index = 0;
    void flush(int end) {
      if (end <= from) return;
      final piece = text.substring(from, end);
      script.addText(piece);
      _length += piece.length;
      from = end;
    }

    while (index < text.length) {
      final (codePoint, length) = ParagraphScript.codePointAt(text, index);
      final stands =
          !UprightText.invisible(codePoint) &&
          (all || UprightText.uprightByDefault(codePoint));
      if (!stands) {
        index += length;
        continue;
      }
      flush(index);
      final advance = upright.advance(style, codePoint);
      final fillsEm =
          advance == style.fontSize && UprightText.fillsEm(codePoint);
      var end = index + length;
      final hangul = UprightText.isHangulSyllable(codePoint);
      if (fillsEm) {
        while (end < text.length) {
          final (next, nextLength) = ParagraphScript.codePointAt(text, end);
          final alike =
              UprightText.fillsEm(next) &&
              !UprightText.invisible(next) &&
              UprightText.isHangulSyllable(next) == hangul &&
              upright.advance(style, next) == advance;
          if (!alike) break;
          end += nextLength;
        }
      }
      final piece = text.substring(index, end);
      script.uprights.add(
        UprightStretch(_length, _length + piece.length, style, advance, piece),
      );
      switch (fillsEm) {
        case true when hangul:
          script
            ..pushHangul(style)
            ..addText(piece)
            ..pop();
        case true:
          script
            ..pushUpright(style)
            ..addText(piece)
            ..pop();
        case false:
          // The room stands for one code unit; a glyph of two is followed
          // by a joiner that takes none.
          script.addSpacer(advance + style.letterSpacing);
          if (length == 2) script.addText('\u2060');
      }
      _length += piece.length;
      index = end;
      from = end;
    }
    flush(text.length);
  }

  /// Writes [text] of `text-combine-upright: all`: set across in the room
  /// of one upright glyph, an em down the line, drawn squeezed to fit it.
  /// The room stands for one code unit and joiners that take none for the
  /// rest.
  void _addCombined(String text, ComputedStyle style) {
    script.uprights.add(
      UprightStretch(
        _length,
        _length + text.length,
        style,
        style.fontSize,
        text,
        combined: true,
      ),
    );
    script.addSpacer(style.fontSize);
    if (text.length > 1) script.addText('\u2060' * (text.length - 1));
    _length += text.length;
  }

  /// Writes [text] as small capitals: letters that would be lowercase (every
  /// letter with [allLetters]) become capitals pushed at a smaller size.
  void _addSmallCaps(
    String text,
    ComputedStyle style, {
    required bool allLetters,
  }) {
    final piece = StringBuffer();
    var small = false;
    void flush() {
      if (piece.isEmpty) return;
      final run = _withBreaks(piece.toString(), style);
      piece.clear();
      if (small) script.pushSmallCaps(style);
      script.addText(run);
      if (small) script.pop();
      _length += run.length;
    }

    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      final upper = char.toUpperCase();
      final isLetter = upper != char.toLowerCase();
      final shrinks = isLetter && (allLetters || char != upper);
      if (shrinks != small) {
        flush();
        small = shrinks;
      }
      piece.write(switch (shrinks) {
        true => upper,
        false => char,
      });
    }
    flush();
  }

  /// [text] with a variation selector it starts with made a word joiner
  /// when text stands before it: the selector belongs to the character
  /// before, in another run, and the text engine shaped the two as one
  /// cluster that neither run's fonts drew, so the character vanished
  /// (wpblog's `<span>↗</span>︎`). The character keeps its default form.
  String _detachedSelector(String text) {
    final first = text.codeUnitAt(0);
    final isSelector = first >= 0xFE00 && first <= 0xFE0F;
    if (!isSelector || _length == 0) return text;
    return '\u2060${text.substring(1)}';
  }

  static const String _softHyphen = '­';

  /// Adds break opportunities inside words for `word-break: break-all` and,
  /// when the paragraph is measured for the narrowest its lines can be, for
  /// the styles that let a word break anywhere (`overflow-wrap: anywhere`,
  /// `word-break: break-word`), as those count in min-content. A laid out
  /// paragraph breaks a word that does not fit by itself.
  String _withBreaks(String written, ComputedStyle style) {
    // Under `hyphens: none` a soft hyphen is no break: a word joiner, as
    // wide as it and one unit long, stands for it.
    final text = switch (style.keywordOf(Prop.hyphens) == Kw.none &&
        written.contains(_softHyphen)) {
      true => written.replaceAll(_softHyphen, '⁠'),
      false => written,
    };
    final measuring =
        mode == AtomicMode.measure || mode == AtomicMode.measureLeast;
    // Text that does not wrap has no breaks to add, and a break added cuts
    // Arabic letters from the ones they join.
    final wraps = style.whiteSpace != Kw.pre && style.whiteSpace != Kw.nowrap;
    final leastBreaks =
        measuring &&
        minimumBreaks &&
        wraps &&
        (style.keywordOf(Prop.overflowWrap) == Kw.anywhere ||
            style.keywordOf(Prop.wordBreak) == Kw.breakWord);
    final wordBreak = style.keywordOf(Prop.wordBreak);
    final breakAll = LineBreakRules.breaksAll(style);
    // Text kept on its line in a paragraph that wraps breaks nowhere, under
    // `pre` as under `nowrap`.
    final keptWhole = _needsNbsp(style.whiteSpace);
    if (keptWhole) return LineBreakRules.keepWhole(text);
    if (!breakAll && !leastBreaks) {
      final spaced = switch (style.whiteSpace == Kw.normal) {
        true => LineBreakRules.markSpaceWraps(text),
        false => text,
      };
      return switch (wordBreak == Kw.keepAll) {
        true => LineBreakRules.keepWords(LineBreakRules.markPairs(spaced)),
        false => LineBreakRules.markPairs(spaced),
      };
    }
    breaksInsideWords = true;
    if (leastBreaks && !breakAll) {
      breaksOnlyInMinimum = true;
      wordsBrokenForMinimum = true;
    }
    final out = StringBuffer();
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      final isSpace = unit == 0x20 || unit == 0x0A || unit == 0x00A0;
      out.writeCharCode(unit);
      if (isSpace) continue;
      final isHighSurrogate = unit >= 0xD800 && unit <= 0xDBFF;
      if (isHighSurrogate) continue;
      out.write('\u200B');
    }
    return out.toString();
  }

  void _startPending() {
    if (_pendingSpace) return;
    _pendingSpace = true;
    _pendingOwner = _textNode;
    _pendingWraps = _wrapsBefore;
  }

  void _takePending(StringBuffer out, String spaceChar) {
    // What follows is this text's: a space within it is its own.
    _wrapsBefore = spaceChar == ' ';
    if (_pendingBreaks > 0) {
      _breaksAt = _length + out.length;
      _breaksLength = _pendingBreaks * 2 - 1;
      // Breaks kept before the first character of this text end the line
      // of the text before it and stay out of this node's slice, as Chrome
      // leaves them out of its box.
      final endsTextBefore = out.isEmpty && _breaksOwner != _textNode;
      switch (endsTextBefore) {
        case true:
          _emitBreaks(_lineBreaks(_pendingBreaks));
        case false:
          out.write(_lineBreaks(_pendingBreaks));
      }
      _pendingBreaks = 0;
      _atLineStart = true;
      _afterSpace = false;
      _previousChar = 0x0A;
      _pendingSpace = false;
      return;
    }
    if (!_pendingSpace) return;
    _pendingSpace = false;
    if (_atLineStart) return;
    final owner = _pendingOwner;
    // A space another text node ended in is its own, as Chrome counts it,
    // and stays out of this node's slice.
    final ownedHere = owner == DocumentArena.noNode || owner == _textNode;
    if (ownedHere) {
      _pendingOwner = DocumentArena.noNode;
      out.write(_pendingChar(spaceChar));
      return;
    }
    _afterSpace = true;
    final at = _length;
    _emitSpace(_pendingChar(spaceChar), engine.style(_textNode));
    _placeAfterSpace(at);
  }

  /// [text], written from [begin], in the `text-transform` of the first
  /// line up to where that line ends.
  String _onFirstLine(
    String text,
    int begin,
    ComputedStyle style,
    int element,
  ) {
    final line = _firstLine;
    if (line == null || begin >= line.end) return text;
    final transform = line.restyle(style, element).textTransform;
    if (transform == style.textTransform || transform == Kw.none) return text;
    final cut = math.min(line.end - begin, text.length);
    return TextTransform.apply(text.substring(0, cut), transform) +
        text.substring(cut);
  }

  String _transform(String text, int transform, int node) {
    switch (transform) {
      case Kw.uppercase:
        return TextTransform.upper(text, turkic: _isTurkic(node, text));
      case Kw.lowercase:
        return TextTransform.lower(text, turkic: _isTurkic(node, text));
      case Kw.capitalize:
        return TextTransform.capitalize(
          text,
          previous: _previousChar,
          turkic: _isTurkic(node, text),
        );
    }
    return text;
  }

  /// A letter, which a word runs on after.
  static const int _letter = 0x61;

  /// Keeps the character [text], written for [raw], ends in for the
  /// `capitalize` of the text after: a space when [raw] ends in white space
  /// that collapses into the space waiting to be written.
  void _noteLastChar(String raw, String text) {
    final collapses =
        raw.isNotEmpty && _isCollapsibleSpace(raw.codeUnitAt(raw.length - 1));
    if (collapses) {
      _previousChar = 0x20;
      return;
    }
    final length = text.length;
    if (length == 0) return;
    final last = text.codeUnitAt(length - 1);
    final high = switch (length > 1) {
      true => text.codeUnitAt(length - 2),
      false => 0,
    };
    final paired =
        last >= 0xDC00 && last <= 0xDFFF && high >= 0xD800 && high <= 0xDBFF;
    _previousChar = switch (paired) {
      true => 0x10000 + ((high - 0xD800) << 10) + (last - 0xDC00),
      false => last,
    };
  }

  /// Whether [text] of [node] holds an i its language, Turkish or
  /// Azerbaijani, cases with or without a dot of its own.
  bool _isTurkic(int node, String text) {
    if (!TextTransform.hasDottedI(text)) return false;
    final arena = engine.arena;
    final langAtom = arena.atoms.intern('lang');
    for (
      var cursor = node;
      cursor != DocumentArena.noNode;
      cursor = arena.flatParent(cursor)
    ) {
      if (arena.attribute(cursor, langAtom) case final declared?) {
        return TextTransform.isTurkic(declared);
      }
    }
    return false;
  }

  /// Ends the paragraph, resolving trailing breaks, and returns its script.
  ParagraphScript finish() {
    // An inline element laid out as a box of its own keeps the space it
    // ends in when its line goes on after it, as Chrome keeps it in the
    // element.
    final keepsSpace =
        _pendingSpace && _pendingBreaks == 0 && _lineGoesOnAfterBlock();
    if (keepsSpace) _flushPending();
    if (_collapsed && tailPlaceholder < 0) {
      // One box on a line of its own, as tall as the lines of the boxes it
      // stands for.
      _flushPending();
      script.pushUndecorated();
      _addLine(_packY + _packHeight - _tailTop);
      script.pop();
      tailPlaceholder = placeholders.length;
      placeholders.add(-1);
      _length++;
      _markContent();
    }
    if (_pendingBreaks > 0) {
      if (!hasContent) {
        _emitRaw('\u200B');
        hasContent = true;
      }
      final extra = _pendingBreaks - 1;
      if (extra > 0) _emitBreaks(_emptyLines(extra));
      _pendingBreaks = 0;
    }
    if (_firstLine case (:final end, restyle: _, breaks: true)) {
      script.endLineAt(end);
    }
    if (clampEnd >= 0) {
      script
        ..clampEnd = clampEnd
        ..endsClamped = script.endLineAt(clampEnd);
    }
    return script;
  }
}
