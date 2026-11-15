import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/absolute_layout.dart';
import 'package:fluffy_render/src/layout/anchor_positioning.dart';
import 'package:fluffy_render/src/layout/anchor_scroll.dart';
import 'package:fluffy_render/src/layout/animated_paint.dart';
import 'package:fluffy_render/src/layout/block_layout.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/broken_alt.dart';
import 'package:fluffy_render/src/layout/collapsed_borders.dart';
import 'package:fluffy_render/src/layout/control_metrics.dart';
import 'package:fluffy_render/src/layout/date_fields.dart';
import 'package:fluffy_render/src/layout/flex_layout.dart';
import 'package:fluffy_render/src/layout/flipped_lines.dart';
import 'package:fluffy_render/src/layout/float_context.dart';
import 'package:fluffy_render/src/layout/foreign_objects.dart';
import 'package:fluffy_render/src/layout/grid_layout.dart';
import 'package:fluffy_render/src/layout/inline_layout.dart';
import 'package:fluffy_render/src/layout/intrinsic_sizes.dart';
import 'package:fluffy_render/src/layout/layout_memo.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/list_box_rows.dart';
import 'package:fluffy_render/src/layout/measured_runs.dart';
import 'package:fluffy_render/src/layout/paint_order.dart';
import 'package:fluffy_render/src/layout/placed_mirror.dart';
import 'package:fluffy_render/src/layout/plain_lines.dart';
import 'package:fluffy_render/src/layout/range_parts.dart';
import 'package:fluffy_render/src/layout/replaced.dart';
import 'package:fluffy_render/src/layout/script_cache.dart';
import 'package:fluffy_render/src/layout/scroll_anchoring.dart';
import 'package:fluffy_render/src/layout/scrollbar_gutter.dart';
import 'package:fluffy_render/src/layout/table_layout.dart';
import 'package:fluffy_render/src/layout/text_transform.dart';
import 'package:fluffy_render/src/layout/transform_list.dart';
import 'package:fluffy_render/src/layout/transform_matrix.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/layout/viewport_deferral.dart';
import 'package:fluffy_render/src/layout/writing_mode.dart';
import 'package:fluffy_render/src/text/text.dart';

/// How a child takes part in its parent's formatting context.
enum FlowKind { skip, block, inline, outOfFlow, floated }

/// Lays out a styled arena: block flow with margin collapsing, inline text
/// through `dart:ui` paragraphs, flexbox, tables and absolute positioning.
/// Results are written to the arena's geometry lanes, relative to the parent's
/// border box, so an unchanged subtree is reused as it is.
final class LayoutEngine {
  LayoutEngine({
    required this.arena,
    required this.styles,
    required FontResolver fonts,
    ParagraphPool? paragraphs,
    ReplacedSizes? replacedSizes,
    TextStyleBuilder? text,
  }) : text = text ?? TextStyleBuilder(arena.atoms, fonts),
       paragraphs = paragraphs ?? ParagraphPool(),
       replaced = replacedSizes ?? const ReplacedSizes() {
    block = BlockLayouter(this);
    inline = InlineLayouter(this);
    flex = FlexLayouter(this);
    table = TableLayouter(this);
    absolute = AbsoluteLayouter(this);
    grid = GridLayouter(this);
    intrinsic = IntrinsicSizer(this);
    deferral = ViewportDeferral(this);
    styles.onRestyle = _restyled;
    this.text.features.values = () => styles.fontFeatureValues;
  }

  final DocumentArena arena;
  final StyleEngine styles;
  final TextStyleBuilder text;

  /// Form controls sized as Chrome sizes them.
  late final ControlMetrics controls = ControlMetrics(
    () => text.freshBoxes,
    text.controlChars,
  );
  final ParagraphPool paragraphs;

  /// Recorded text of runs, keyed like [paragraphs].
  final TextPictureCache pictures = TextPictureCache();

  /// Recorded text shadows of runs, keyed by run and shadow pass (see
  /// [TextShadows.maxPasses]).
  final TextPictureCache shadowPictures = TextPictureCache(
    capacity: 256,
    maxBytes: 8 * 1024 * 1024,
  );
  final ReplacedSizes replaced;
  late final LayoutStore store = LayoutStore(math.max(arena.capacity, 64));

  /// Transform and opacity of running animations, which painting and hit
  /// testing read ahead of the computed style.
  final AnimatedPaint animated = AnimatedPaint();

  /// Stacking contexts, `z-index` and tree order, as painting and hit
  /// testing both read them.
  late final PaintOrder paintOrder = PaintOrder(this);

  late final int _openAtom = arena.atoms.intern('open');

  late final BlockLayouter block;

  /// The second layout flex and grid items keep (see [LayoutMemo]).
  late final LayoutMemo memo = LayoutMemo(this);

  /// The HTML content of the `<foreignObject>` elements of inline SVG.
  late final ForeignObjects foreignObjects = ForeignObjects(this);
  late final InlineLayouter inline;
  late final FlexLayouter flex;
  late final TableLayouter table;
  late final AbsoluteLayouter absolute;
  late final GridLayouter grid;
  late final IntrinsicSizer intrinsic;

  /// Which blocks below the view were estimated rather than laid out.
  late final ViewportDeferral deferral;

  final Map<(String, int), double> _labelWidths = {};

  /// Moves everything laid out inside [node] down by [shift], as vertical
  /// centring in a table cell or a button needs.
  void shiftContent(int node, double shift) {
    final items = store.paintItems[node];
    if (items != null) {
      for (final item in items) {
        if (item >= 0) {
          setPosition(item, x(item), y(item) + shift);
          continue;
        }
        final run = store.runs[node]?[-1 - item];
        if (run == null) continue;
        run.y += shift;
        inline.placeRun(run);
      }
    }
    final floating = store.outOfFlow[node];
    if (floating == null) return;
    for (final child in floating) {
      // A box met on a line moved with the line.
      if (store.staticLine[child] != 0) continue;
      store.staticY[child] += shift;
    }
  }

  /// The content size of a replaced or form-control element. A `<select>` is
  /// as wide as its widest option plus room for the arrow.
  ///
  /// Kept in lanes like intrinsic widths: a picture that arrives raises the
  /// layout flag of its box, or retires every cache at once.
  ReplacedBox? measureReplaced(int node, ComputedStyle style) {
    final measured = _measuredReplaced(node, style);
    if (measured == null) return null;
    final box = _ruledRatio(node, style, measured);
    if (!standsUpright(node)) return box;
    // A picture in a turned frame keeps its size as the page sees it, so
    // the frame is given it turned.
    return (width: box.height, height: box.width, ratio: box.ratio);
  }

  /// [box] in the proportions `aspect-ratio` gives a picture: they replace
  /// its own unless the value starts with `auto` and it has some. The side
  /// its height attribute alone gives stays.
  ReplacedBox _ruledRatio(int node, ComputedStyle style, ReplacedBox box) {
    final atom = style.rawAtom(Prop.aspectRatio);
    if (atom < 0) return box;
    final tag = arena.tagAtom[node];
    final picture =
        tag == Atoms.img ||
        switch (arena.atoms.resolve(tag)) {
          'svg' || 'canvas' || 'video' || 'iframe' || 'embed' => true,
          _ => false,
        };
    if (!picture) return box;
    final ratio = block.aspectRatio(style);
    if (ratio == null) return box;
    final keepsOwn =
        box.ratio && arena.atoms.resolve(atom).toLowerCase().contains('auto');
    if (keepsOwn) return box;
    // A picture that did not load and shows nothing has no size at all,
    // yet the proportions the style gives, which its width or height then
    // sizes the other side by.
    if (box.width <= 0 &&
        box.height <= 0 &&
        tag == Atoms.img &&
        replaced.isBroken(node)) {
      return (width: ratio, height: 1.0, ratio: true);
    }
    final sized = sizedBy(node);
    final heightAlone =
        arena.attribute(sized, Atoms.height) != null &&
        !BrokenAlt.setsAside(style, Atoms.height) &&
        (arena.attribute(sized, Atoms.width) == null ||
            BrokenAlt.setsAside(style, Atoms.width));
    if (heightAlone) {
      return (width: box.height * ratio, height: box.height, ratio: true);
    }
    return (width: box.width, height: box.width / ratio, ratio: true);
  }

  /// Whether the replaced box [node] is a picture in lines that run down,
  /// which Chrome draws upright as the page sees it, not turned with the
  /// lines as text is.
  bool standsUpright(int node) {
    if (!writing.inUse || !writing.laysOutTurned(node)) return false;
    final tag = arena.tagAtom[node];
    if (tag == Atoms.img) return !replaced.isBroken(node);
    return switch (arena.atoms.resolve(tag)) {
      'svg' || 'canvas' || 'video' || 'iframe' || 'embed' => true,
      _ => false,
    };
  }

  ReplacedBox? _measuredReplaced(int node, ComputedStyle style) {
    store.ensure(node + 1);
    final fresh = isMeasureFresh(
      node,
      store.replacedStamp,
      store.replacedCleanEpoch,
    );
    if (fresh) {
      return switch (store.replacedKind[node]) {
        LayoutStore.replacedNone => null,
        final kind => (
          width: store.replacedWidth[node],
          height: store.replacedHeight[node],
          ratio: kind == LayoutStore.replacedWithRatio,
        ),
      };
    }
    final box = _measureReplaced(node, style);
    store.replacedKind[node] = switch (box) {
      null => LayoutStore.replacedNone,
      (ratio: true, width: _, height: _) => LayoutStore.replacedWithRatio,
      _ => LayoutStore.replacedFree,
    };
    store.replacedWidth[node] = box?.width ?? 0;
    store.replacedHeight[node] = box?.height ?? 0;
    return box;
  }

  /// Whether a measure of [node] that [stamps] and [cleanEpochs] guard still
  /// holds: it was taken in this pass, or in an earlier one with nothing
  /// dirty below the box since. Marks it taken in this pass either way, so a
  /// stale measure is taken again once.
  ///
  /// A box is often measured before its own layout clears its dirty flag in
  /// the same pass, and what it measured then is what it holds afterwards:
  /// nothing edits the tree while layout runs, and an edit after it raises
  /// the flag on the box and every box above it again.
  bool isMeasureFresh(int node, Int32List stamps, Int32List cleanEpochs) {
    final stamp = pass + 1;
    if (stamps[node] == stamp) return true;
    final clean = arena.dirtyFlags[node] & DirtyFlags.layout == 0;
    stamps[node] = stamp;
    if (clean && cleanEpochs[node] == store.epoch) return true;
    cleanEpochs[node] = store.epoch;
    return false;
  }

  /// The element whose `width` and `height` attributes size the picture
  /// [node]: the `<source>` it shows the image of when that has them, as
  /// Chrome maps a source's dimensions onto its image, else [node].
  int sizedBy(int node) {
    if (arena.tagAtom[node] != Atoms.img) return node;
    return PictureSource.sizedBy(arena, node, styles.environment);
  }

  ReplacedBox? _measureReplaced(int node, ComputedStyle style) {
    // A picture that did not load and whose `alt` is empty stands for
    // nothing, in a line as Chrome lays it out, whatever its sizes.
    if (showsNothing(node, style)) {
      return (width: 0, height: 0, ratio: false);
    }
    final sized = sizedBy(node);
    final measured = switch (sized == node) {
      true => replaced.measure(arena, node, style),
      false => replaced.sourceSizedImage(arena, node, sized, style),
    };
    if (measured == null) return measured;
    final box = _attributeBorderBox(node, sized, style, measured);
    final unsized =
        !BrokenAlt.givesSize(arena, sized, Atoms.width, style: style) &&
        !BrokenAlt.givesSize(arena, sized, Atoms.height, style: style);
    if (unsized) {
      if (_brokenAltBox(node, style) case final alt?) return alt;
    }
    if (_rangeHeight(node, style) case final height?) {
      return (width: box.width, height: height, ratio: false);
    }
    if (replaced.buttonLabel(arena, node) case final label?) {
      return (
        width: LayoutUnit.ceil(_labelWidth(label, node, style)),
        height: controls.buttonHeight(style),
        ratio: false,
      );
    }
    if (arena.tagAtom[node] == Atoms.textarea) {
      final area = controls.areaSize(
        style,
        _countOf(node, 'cols', ControlMetrics.defaultCols),
        _countOf(node, 'rows', ControlMetrics.defaultRows),
      );
      return (width: area.width, height: area.height, ratio: false);
    }
    if (_isFileInput(node)) {
      return controls.fileSize(style, _labelWidth('0', node, style));
    }
    if (DateFields.of(arena, node) case final fields?) {
      return controls.dateSize(
        style,
        fields,
        (text) => _labelWidth(text, node, style),
      );
    }
    if (replaced.controlKind(arena, node) == ControlKind.field) {
      // A `width` attribute only sizes a picture, not a field.
      final width = controls.fieldWidth(style, _fieldSize(node));
      return (
        width: width,
        height: controls.fieldHeight(style),
        ratio: false,
      );
    }
    if (arena.tagAtom[node] != Atoms.select) return box;
    if (ControlMetrics.isBaseSelect(style) &&
        replaced.listBoxRows(arena, node) == null) {
      // An empty label takes no room, though the gap stays.
      final label = switch (ControlMetrics.selectedLabel(arena, node)) {
        '' => 0.0,
        final text => _labelWidth(text, node, style),
      };
      return controls.baseSelect(label, style);
    }
    var widest = 0.0;
    final listBox = replaced.listBoxRows(arena, node) != null;
    for (final option in arena.descendants(node)) {
      if (arena.tagAtom[option] != Atoms.option) continue;
      final label = arena
          .textContent(option)
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');
      // A list box starts an option in an optgroup further in.
      final indent = switch (listBox && ListBoxRows.inGroup(arena, option)) {
        true => ListBoxRows.groupIndent,
        false => 0.0,
      };
      final width = _labelWidth(label, node, style) + indent;
      if (width > widest) widest = width;
    }
    return switch (replaced.listBoxRows(arena, node)) {
      final rows? => controls.listBox(widest, rows, style),
      null => controls.select(widest, style),
    };
  }

  /// The content height of the range input [node] from the styles of its
  /// track and thumb, or `null` when it is not one.
  double? _rangeHeight(int node, ComputedStyle style) {
    if (arena.tagAtom[node] != Atoms.input) return null;
    final parts = styles.sliderPartsOf(node);
    if (parts == null) return null;
    return RangeParts.height(
      style,
      parts.track,
      parts.thumb,
      units,
      listed: ReplacedSizes.hasDatalist(arena, node),
    );
  }

  /// Whether [node] is an `<input type=file>`.
  bool _isFileInput(int node) =>
      arena.tagAtom[node] == Atoms.input &&
      (arena.attribute(node, Atoms.typeAttr) ?? '').trim().toLowerCase() ==
          'file';

  /// The number the attribute [name] of [node] gives, or [fallback].
  int _countOf(int node, String name, int fallback) =>
      ControlMetrics.positive(
        arena.attribute(node, arena.atoms.intern(name)),
      ) ??
      fallback;

  /// How many characters the text field [node] shows: its `size`, which
  /// only the types that take text read.
  int _fieldSize(int node) {
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    return switch (type) {
      'number' ||
      'date' ||
      'datetime-local' ||
      'month' ||
      'time' ||
      'week' => ControlMetrics.defaultSize,
      _ => _countOf(node, 'size', ControlMetrics.defaultSize),
    };
  }

  /// [box], the size of the picture [node], with the sizes its `width` and
  /// `height` attributes give taken as the border box where its style sizes
  /// the border box: the attributes are presentational hints for `width`
  /// and `height`, which `box-sizing: border-box` measures with the padding
  /// and border, as Chrome does (ghpricing's padded logos, 32px too tall).
  /// A side its attribute does not give keeps the picture's proportions.
  ReplacedBox _attributeBorderBox(
    int node,
    int sized,
    ComputedStyle style,
    ReplacedBox box,
  ) {
    if (arena.tagAtom[node] != Atoms.img || !style.sizesBorderBox) return box;
    final wide = BrokenAlt.givesSize(arena, sized, Atoms.width, style: style);
    final tall = BrokenAlt.givesSize(arena, sized, Atoms.height, style: style);
    if (!wide && !tall) return box;
    final metrics = BoxMetrics(style, 0, units);
    final extraWidth = metrics.extraWidth;
    final extraHeight = metrics.extraHeight;
    if (extraWidth == 0 && extraHeight == 0) return box;
    var width = box.width;
    var height = box.height;
    if (wide && tall) {
      width = math.max(0.0, width - extraWidth);
      height = math.max(0.0, height - extraHeight);
    } else if (wide) {
      final ratio = switch (width > 0) {
        true => height / width,
        false => 0.0,
      };
      width = math.max(0.0, width - extraWidth);
      height = width * ratio;
    } else {
      final ratio = switch (height > 0) {
        true => width / height,
        false => 0.0,
      };
      height = math.max(0.0, height - extraHeight);
      width = height * ratio;
    }
    return (width: width, height: height, ratio: box.ratio);
  }

  /// Whether [node] is a picture that did not load and is laid out as a
  /// block: not in a line, and not given both its sizes. Chrome shows it as
  /// a block of its own holding the icon and the `alt` text, so it is as
  /// wide as the room it has unless it is given a width, and as tall as
  /// what it holds unless it is given a height.
  bool isBrokenBlockPicture(int node, ComputedStyle style) {
    if (arena.tagAtom[node] != Atoms.img || !replaced.isBroken(node)) {
      return false;
    }
    final inLine =
        style.display == Kw.inline || style.display == Kw.inlineBlock;
    if (inLine) return false;
    return !BrokenAlt.isSized(this, node, style);
  }

  /// Whether [node] is a control Chrome lays out as a scroll container
  /// whatever its overflow computes to: a textarea, whose editor scrolls its
  /// text. A flex or grid container gives it no content-based minimum.
  bool scrollsAsControl(int node) => arena.tagAtom[node] == Atoms.textarea;

  /// Whether [node] is a picture in a line that did not load, has an empty
  /// `alt` and is not given both its sizes: it stands for nothing, and
  /// Chrome lays it out as an empty inline box, whatever width it is given.
  bool showsNothing(int node, ComputedStyle style) {
    if (arena.tagAtom[node] != Atoms.img) return false;
    if (style.numberOf(Prop.replacedInline) != 1) return false;
    final alt = arena.attribute(node, arena.atoms.intern('alt'));
    if (alt == null || alt.trim().isNotEmpty) return false;
    return replaced.isBroken(node) && !BrokenAlt.isSized(this, node, style);
  }

  /// A picture that did not load and has `alt` text, out of a line: as big
  /// as its icon and the text on one line, as Chrome sizes the fallback; as
  /// big as its icon alone when it has no `alt` attribute.
  ReplacedBox? _brokenAltBox(int node, ComputedStyle style) {
    if (arena.tagAtom[node] != Atoms.img || !replaced.isBroken(node)) {
      return null;
    }
    final alt = BrokenAlt.textOf(this, node);
    if (alt.isEmpty) {
      if (arena.hasAttribute(node, arena.atoms.intern('alt'))) return null;
      return (
        width: BrokenAlt.iconSize,
        height: BrokenAlt.iconSize,
        ratio: false,
      );
    }
    final styleId = arena.styleId[node];
    final (_, widest) = BrokenAlt.widthsOf(this, alt, style, styleId);
    final (height, _) = BrokenAlt.linesAt(this, alt, style, styleId, widest);
    return (width: widest, height: height, ratio: false);
  }

  /// The width [label] takes in the font of [node], shaped once per style.
  double _labelWidth(String raw, int node, ComputedStyle style) {
    final label = TextTransform.apply(raw, style.textTransform);
    final key = (label, arena.styleId[node]);
    if (_labelWidths[key] case final known?) return known;
    text.prepareText(label, style);
    final paragraph =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
              )
              ..pushStyle(text.textStyle(style))
              ..addText(label))
            .build()
          ..layout(const ui.ParagraphConstraints(width: 100000));
    final width = paragraph.longestLine;
    paragraph.dispose();
    if (_labelWidths.length > 256) _labelWidths.clear();
    return _labelWidths[key] = width;
  }

  /// The float exclusions of the block formatting context being laid out, or
  /// `null` when the page has no floats.
  FloatContext? floats;

  /// Where the border box of the block being laid out sits in the
  /// coordinates of [floats]; the caller sets it before laying a child out.
  double floatX = 0;
  double floatY = 0;

  /// The lines the `-webkit-line-clamp` of the box being laid out still lets
  /// its runs take: 0 when none clamps them, negative once the last was
  /// taken.
  int clampLeft = 0;

  /// The run whose last line the line clamp of the box being laid out
  /// ended at with all its text shown, until what follows in that box
  /// gives it an ellipsis.
  InlineRun? clampTail;

  /// Font size of the root element, for `rem` lengths read at layout time.
  double rootFontSize = 16;

  /// Scroll positions of boxes with `overflow: auto | scroll | hidden`.
  final Map<int, ui.Offset> scrollOffsets = {};

  /// How far [node] can scroll each way: the end of [scrollRange].
  ui.Offset maxScroll(int node) => scrollRange(node).bottomRight;

  /// The scroll offsets [node] can take, along each axis it scrolls on:
  /// [scrollBounds]. A box that is no scroll container, `overflow: clip` or
  /// `visible`, scrolls nowhere, nor does a scroller along an axis that is
  /// `clip`, as in Chrome, whatever a script asks.
  ui.Rect scrollRange(int node) {
    final style = this.style(node);
    if (!style.isScrollContainer) return ui.Rect.zero;
    final bounds = scrollBounds(node, style);
    final (left, right) = switch (style.overflowX) {
      Kw.clip => (0.0, 0.0),
      _ => (bounds.left, bounds.right),
    };
    final (top, bottom) = switch (style.overflowY) {
      Kw.clip => (0.0, 0.0),
      _ => (bounds.top, bounds.bottom),
    };
    return ui.Rect.fromLTRB(left, top, right, bottom);
  }

  /// The scroll offsets that bring every part of what the scroller [node]
  /// holds into its view, in the frame the box stands in, where its scroll
  /// is applied: from where its content starts, so a box that reads from
  /// the right scrolls left from 0, and one whose lines are turned scrolls
  /// as its turned frame stands in the page (see
  /// [WritingModes.outerScroll]).
  ui.Rect scrollBounds(int node, ComputedStyle style) {
    final turns = writing.inUse && writing.isRoot(node);
    if (!turns) return _scrollBoundsIn(node, style, width(node), height(node));
    final inner = writing.innerStyle(node);
    final bounds = _scrollBoundsIn(node, inner, height(node), width(node));
    return writing.outerScroll(node, bounds);
  }

  /// [scrollBounds] of [node] in the frame its content is laid out in, its
  /// sides read from [style] and its border box [boxWidth] by [boxHeight]
  /// there.
  ui.Rect _scrollBoundsIn(
    int node,
    ComputedStyle style,
    double boxWidth,
    double boxHeight,
  ) {
    final metrics = BoxMetrics(style, boxWidth, units);
    final clientWidth = boxWidth - metrics.borderLeft - metrics.borderRight;
    final clientHeight = boxHeight - metrics.borderTop - metrics.borderBottom;
    final reachX = math.max(
      0.0,
      store.contentRight[node] - metrics.borderLeft - clientWidth,
    );
    final reachY = math.max(
      0.0,
      store.contentBottom[node] - metrics.borderTop - clientHeight,
    );
    final (fromRight, fromBottom) = _scrollOrigin(style);
    final (left, right) = switch (fromRight) {
      true => (-_startReach(node, metrics, false), 0.0),
      false => (0.0, reachX),
    };
    final (top, bottom) = switch (fromBottom) {
      true => (-_startReach(node, metrics, true), 0.0),
      false => (0.0, reachY),
    };
    return ui.Rect.fromLTRB(left, top, right, bottom);
  }

  /// Whether a box of [style] scrolls from its right and from its bottom:
  /// the side its content starts from. A box reading from the right starts
  /// there; a flex container starts where its main axis does, reversed or
  /// read from the right, and where its lines do, which `wrap-reverse`
  /// stacks from the far side, as Chrome puts its scroll origin.
  static (bool, bool) _scrollOrigin(ComputedStyle style) {
    final rtl = style.keywordOf(Prop.direction) == Kw.rtl;
    final display = style.display;
    if (display != Kw.flex && display != Kw.inlineFlex) return (rtl, false);
    final direction = style.keywordOf(Prop.flexDirection);
    final wrapReverse = style.keywordOf(Prop.flexWrap) == Kw.wrapReverse;
    return switch (direction) {
      Kw.row => (rtl, wrapReverse),
      Kw.rowReverse => (!rtl, wrapReverse),
      Kw.columnReverse => (rtl != wrapReverse, true),
      _ => (rtl != wrapReverse, false),
    };
  }

  /// [_startReach] of the scrollers asked about since layout pass
  /// [_reachPass] ended, across and down: the walk covers all a scroller
  /// holds, and [scrollOf] asks for it for each scroller around every box
  /// placed.
  final Map<int, double> _leftReaches = {};
  final Map<int, double> _topReaches = {};
  var _reachPass = -1;

  /// How far what [node] holds reaches left of its padding box, or above
  /// it when [down]: the border boxes of its children where relative
  /// offsets move them, the margin boxes of those in flow with its padding
  /// on that side past them, which ends the content of a box that starts
  /// from the far side, its lines, the boxes placed against it, and
  /// whatever those hold further out (see [_innerStart]).
  double _startReach(int node, BoxMetrics metrics, bool down) {
    // A pass may ask before its boxes are all placed: only what it left
    // behind is kept.
    final settled = !styles.holdNewBoxes;
    final known = switch (down) {
      true => _topReaches,
      false => _leftReaches,
    };
    if (settled && _reachPass == pass) {
      if (known[node] case final reach?) return reach;
    }
    final reach = _measureStartReach(node, metrics, down);
    if (settled) {
      if (_reachPass != pass) {
        _leftReaches.clear();
        _topReaches.clear();
        _reachPass = pass;
      }
      known[node] = reach;
    }
    return reach;
  }

  /// Where the box [node] stands across, or down when [down], in its
  /// parent, moved by its relative offset.
  double _startOf(int node, bool down) => switch (down) {
    true => y(node) + store.offsetY[node],
    false => x(node) + store.offsetX[node],
  };

  double _measureStartReach(int node, BoxMetrics metrics, bool down) {
    var inflow = double.infinity;
    var start = double.infinity;
    final items = store.paintItems[node];
    if (items != null) {
      for (final item in items) {
        if (item >= 0) {
          start = math.min(start, _startOf(item, down));
          if (style(item).isOutOfFlow) continue;
          inflow = math.min(inflow, _marginStartEdge(item, down));
          start = math.min(
            start,
            _startOf(item, down) + _innerStart(item, down),
          );
          continue;
        }
        final run = store.runs[node]?[-1 - item];
        if (run == null) continue;
        inflow = math.min(inflow, switch (down) {
          true => run.y,
          false => run.x,
        });
        for (final atomic in run.atomics) {
          inflow = math.min(inflow, _marginStartEdge(atomic, down));
          start = math.min(
            start,
            _startOf(atomic, down) + _innerStart(atomic, down),
          );
        }
      }
    }
    final placed = store.outOfFlow[node];
    if (placed != null) {
      for (final child in placed) {
        if (style(child).position == Kw.fixed && isViewportFixed(child)) {
          continue;
        }
        start = math.min(
          start,
          _startOf(child, down) + _innerStart(child, down),
        );
      }
    }
    final (padding, border) = switch (down) {
      true => (metrics.paddingTop, metrics.borderTop),
      false => (metrics.paddingLeft, metrics.borderLeft),
    };
    start = math.min(start, inflow - padding);
    if (start == double.infinity) return 0;
    return math.max(0.0, border - start);
  }

  /// How far left of its own left edge, or above its top when [down], the
  /// boxes and lines [node] holds reach, never past the other way: its
  /// children in flow and what they hold, its lines and inline blocks, and
  /// the boxes placed against it; nothing of a box that clips what it
  /// holds, or lays it out turned.
  double _innerStart(int node, bool down) {
    if (style(node).clipsContent) return 0;
    if (writing.inUse && writing.isRoot(node)) return 0;
    var start = 0.0;
    final items = store.paintItems[node];
    if (items != null) {
      for (final item in items) {
        if (item >= 0) {
          // A box placed out of flow counts with the box it is placed
          // against.
          if (style(item).isOutOfFlow) continue;
          start = math.min(
            start,
            _startOf(item, down) + _innerStart(item, down),
          );
          continue;
        }
        final run = store.runs[node]?[-1 - item];
        if (run == null) continue;
        start = math.min(start, switch (down) {
          true => run.y,
          false => run.x,
        });
        for (final atomic in run.atomics) {
          start = math.min(
            start,
            _startOf(atomic, down) + _innerStart(atomic, down),
          );
        }
      }
    }
    final placed = store.outOfFlow[node];
    if (placed != null) {
      for (final child in placed) {
        if (style(child).position == Kw.fixed && isViewportFixed(child)) {
          continue;
        }
        start = math.min(
          start,
          _startOf(child, down) + _innerStart(child, down),
        );
      }
    }
    return start;
  }

  /// The left edge, or top edge when [down], of the in-flow box [node] as
  /// scrollable overflow counts it: its margin box, or its border box where
  /// a negative margin pulls that further in.
  double _marginStartEdge(int node, bool down) => switch (down) {
    true => y(node) - math.max(0.0, store.marginTop[node]),
    false => x(node) - math.max(0.0, store.marginLeft[node]),
  };

  /// How far the content of [node] reaches past its padding box, never
  /// less than nothing: what `scrollWidth` and `scrollHeight` add to its
  /// client size.
  ui.Offset contentReach(int node, ComputedStyle style) {
    final metrics = BoxMetrics(style, width(node), units);
    final clientWidth = width(node) - metrics.borderLeft - metrics.borderRight;
    final clientHeight =
        height(node) - metrics.borderTop - metrics.borderBottom;
    final scrollWidth = store.contentRight[node] - metrics.borderLeft;
    final scrollHeight = store.contentBottom[node] - metrics.borderTop;
    return ui.Offset(
      math.max(0, scrollWidth - clientWidth),
      math.max(0, scrollHeight - clientHeight),
    );
  }

  /// The scroll position of [node], kept inside what it can scroll.
  ui.Offset scrollOf(int node) {
    final stored = scrollOffsets[node];
    if (stored == null) return ui.Offset.zero;
    final range = scrollRange(node);
    return ui.Offset(
      stored.dx.clamp(range.left, range.right),
      stored.dy.clamp(range.top, range.bottom),
    );
  }

  /// How far the page is scrolled down. Fixed boxes placed against an
  /// anchor in the page choose among the positions they try in the view as
  /// it is now.
  double pageScrollY = 0;

  /// Tells the layout the page is at [y], and marks the boxes that pick
  /// their position by the view for layout when it moved.
  void setPageScroll(double y) {
    if (y == pageScrollY) return;
    pageScrollY = y;
    if (_anchorsInUse) anchorScrolls.pageMoved();
    onScrolled?.call();
  }

  /// Told when the page or a box scrolled, for what follows scrolling,
  /// such as animations on scroll timelines.
  void Function()? onScrolled;

  /// Moves [node]'s scroll position; returns whether it changed.
  bool setScroll(int node, double x, double y) {
    final range = scrollRange(node);
    final next = ui.Offset(
      x.clamp(range.left, range.right),
      y.clamp(range.top, range.bottom),
    );
    final before = scrollOf(node);
    if (next == before) return false;
    // Content estimated past the box's view may scroll into it, so the box
    // is laid out again for its new view.
    if (deferral.isPartial(node)) arena.markDirty(node, DirtyFlags.layout);
    switch (next == ui.Offset.zero) {
      case true:
        scrollOffsets.remove(node);
      case false:
        scrollOffsets[node] = next;
    }
    if (_anchorsInUse && !anchorScrolls.isEmpty) {
      anchorScrolls.scrollerMoved(node);
    }
    onScrolled?.call();
    return true;
  }

  /// How far a `position: sticky` box is pushed to stay at its `top` or
  /// `bottom` inset from the viewport while its parent is in view. [top] and
  /// [height] are its box in document space, [parentTop] and [parentBottom]
  /// the box it may not leave, and [scrollY] the viewport's position.
  double stickyShift(
    int node, {
    required double top,
    required double height,
    required double parentTop,
    required double parentBottom,
    required double scrollY,
    double? viewHeight,
  }) {
    final style = this.style(node);
    if (style.position != Kw.sticky) return 0;
    final view = viewHeight ?? viewportHeight;
    var shift = 0.0;
    if (style.kindOf(Prop.top) == ValueKind.length) {
      final inset = style.lengthOf(Prop.top, view);
      shift = math.max(0.0, scrollY + inset - top);
    } else if (style.kindOf(Prop.bottom) == ValueKind.length) {
      final inset = style.lengthOf(Prop.bottom, view);
      shift = math.min(0.0, scrollY + view - inset - (top + height));
    }
    // In the box that scrolls it, a sticky box may go as far down as that
    // box's content reaches, not only its view.
    final (parent, low, high) = _stickyBounds(
      node,
      style,
      parentTop,
      parentBottom,
      vertical: true,
    );
    final inScroller =
        viewHeight != null &&
        parent != DocumentArena.noNode &&
        arena.isElement(parent) &&
        (_scrollsContent(this.style(parent).overflowX) ||
            _scrollsContent(this.style(parent).overflowY));
    final reach = switch (inScroller) {
      true => maxScroll(parent).dy,
      false => 0.0,
    };
    // The box keeps its margin box inside its parent's content box.
    var inner = (top: low, bottom: high);
    if (parent != DocumentArena.noNode && arena.isElement(parent)) {
      final around = BoxMetrics(this.style(parent), 0, units);
      final own = BoxMetrics(style, 0, units);
      inner = (
        top: low + around.contentTop + own.marginTop,
        bottom:
            high - (around.extraHeight - around.contentTop) - own.marginBottom,
      );
    }
    final below = math.max(0.0, inner.bottom + reach - (top + height));
    final above = math.min(0.0, inner.top - top);
    return shift.clamp(above, below);
  }

  /// How far a `position: sticky` box is pushed across to stay at its
  /// `left` or `right` inset from the view it sticks in: the page's, which
  /// is not scrolled across, or, given [viewWidth], that of the box that
  /// scrolls it, whose left edge stands at [scrollX]. [left] and [width] are
  /// its box in document space and [parentLeft] and [parentRight] the box
  /// it may not leave.
  double stickyShiftX(
    int node, {
    required double left,
    required double width,
    required double parentLeft,
    required double parentRight,
    double scrollX = 0,
    double? viewWidth,
  }) {
    final style = this.style(node);
    if (style.position != Kw.sticky) return 0;
    final view = viewWidth ?? this.viewWidth;
    final shift = switch ((
      style.kindOf(Prop.left) == ValueKind.length,
      style.kindOf(Prop.right) == ValueKind.length,
    )) {
      (true, _) => math.max(
        0.0,
        scrollX + style.lengthOf(Prop.left, view) - left,
      ),
      (false, true) => math.min(
        0.0,
        scrollX + view - style.lengthOf(Prop.right, view) - (left + width),
      ),
      (false, false) => 0.0,
    };
    if (shift == 0) return 0;
    // In the box that scrolls it, a sticky box may go as far across as that
    // box's content reaches, not only its view.
    final (parent, low, high) = _stickyBounds(
      node,
      style,
      parentLeft,
      parentRight,
      vertical: false,
    );
    final inScroller =
        viewWidth != null &&
        parent != DocumentArena.noNode &&
        arena.isElement(parent) &&
        (_scrollsContent(this.style(parent).overflowX) ||
            _scrollsContent(this.style(parent).overflowY));
    final reach = switch (inScroller) {
      true => maxScroll(parent).dx,
      false => 0.0,
    };
    // Its margins stay inside the box it may not leave.
    final after = math.max(
      0.0,
      high + reach - store.marginRight[node] - (left + width),
    );
    final before = math.min(0.0, low + store.marginLeft[node] - left);
    return shift.clamp(before, after);
  }

  /// The box a sticky box [node] of [style] is held in, and its edges
  /// along one axis in the space of [low] and [high], the edges of its
  /// parent there: a table cell or row is held in its table, past its rows
  /// and row groups, as in Chrome; any other box in its parent.
  (int, double, double) _stickyBounds(
    int node,
    ComputedStyle style,
    double low,
    double high, {
    required bool vertical,
  }) {
    final parent = arena.flatParent(node);
    final display = style.display;
    if (display != Kw.tableCell && display != Kw.tableRow) {
      return (parent, low, high);
    }
    var cursor = parent;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final around = this.style(cursor).display;
      if (around == Kw.table || around == Kw.inlineTable) break;
      cursor = arena.flatParent(cursor);
    }
    final found = cursor != DocumentArena.noNode && arena.isElement(cursor);
    if (!found || cursor == parent) return (parent, low, high);
    final from = borderBoxInDocument(parent);
    final to = borderBoxInDocument(cursor);
    return switch (vertical) {
      true => (cursor, low + to.top - from.top, high + to.bottom - from.bottom),
      false => (
        cursor,
        low + to.left - from.left,
        high + to.right - from.right,
      ),
    };
  }

  /// The view a `position: sticky` box [node] sticks in when that is not
  /// the page's: the nearest box above it that scrolls its content, as the
  /// document y of its view's top with no box scrolled, how far it is
  /// scrolled and how tall its view is, and the same across. `null` for the page's view. A box
  /// that sticks in a box of its own does not move as the page scrolls:
  /// developer.mozilla.org's sidebar header, which stuck to the page, made
  /// every frame of a scroll paint the whole view again.
  ({
    double top,
    double scroll,
    double height,
    double left,
    double scrollX,
    double width,
  })?
  stickyPort(int node) {
    var cursor = arena.flatParent(node);
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final tag = arena.tagAtom[cursor];
      if (tag == Atoms.html || tag == Atoms.body) return null;
      final style = this.style(cursor);
      if (_scrollsContent(style.overflowX) ||
          _scrollsContent(style.overflowY)) {
        // The view is the box's scrollport less its padding, as Chrome
        // keeps a sticky box inside it.
        final outer = arena.flatParent(cursor);
        final basis = switch (outer) {
          DocumentArena.noNode => viewWidth,
          _ => width(outer),
        };
        final metrics = BoxMetrics(style, basis, units);
        final before = metrics.borderTop + metrics.paddingTop;
        final after = metrics.borderBottom + metrics.paddingBottom;
        final start = metrics.borderLeft + metrics.paddingLeft;
        final end = metrics.borderRight + metrics.paddingRight;
        final (originLeft, originTop) = layoutOrigin(cursor);
        final scroll = scrollOf(cursor);
        return (
          top: originTop + before,
          scroll: scroll.dy,
          height: math.max(0.0, height(cursor) - before - after),
          left: originLeft + start,
          scrollX: scroll.dx,
          width: math.max(0.0, width(cursor) - start - end),
        );
      }
      cursor = arena.flatParent(cursor);
    }
    return null;
  }

  static bool _scrollsContent(int overflow) =>
      overflow == Kw.hidden || overflow == Kw.auto || overflow == Kw.scroll;

  double viewportWidth = 800;

  /// The width of the view the page is laid out in: the viewport less a
  /// gutter the root keeps for the view's scrollbar.
  double get viewWidth {
    final root = rootElement();
    if (root == DocumentArena.noNode) return viewportWidth;
    return viewportWidth - ScrollbarGutter.ofView(style(root));
  }

  double viewportHeight = 600;

  /// Blocks laid out, rather than reused, since the engine was made.
  int blocksLaidOut = 0;

  /// Blocks found clean and kept as laid out, since the engine was made.
  int blocksReused = 0;

  /// The most blocks one pass lays out; zero for the limit every page gets,
  /// a floor and a share for each node of the document, which no pass of a
  /// real page comes near (a block is laid out again a few times at most).
  /// A pass that passes it lays out nothing more, and [onBudget] hears.
  int blockAllowance = 0;

  /// Told when a pass is stopped, once for each pass.
  BudgetReporter? onBudget;

  /// Whether the pass that ran last was stopped by its allowance.
  bool passStopped = false;

  var _passFirstBlock = 0;
  var _passBlockLimit = 0;

  void _beginBudget() {
    passStopped = false;
    _passFirstBlock = blocksLaidOut;
    _passBlockLimit = switch (blockAllowance > 0) {
      true => blockAllowance,
      false => math.max(
        PageLimits.layoutBlocksFloor,
        PageLimits.layoutBlocksPerNode * arena.length,
      ),
    };
  }

  /// Whether the pass has laid out all it may. The first box that finds it
  /// so reports it.
  bool get blocksSpent {
    if (blocksLaidOut - _passFirstBlock < _passBlockLimit) return false;
    if (!passStopped) {
      passStopped = true;
      onBudget?.call(BudgetExceeded('layout boxes', _passBlockLimit));
    }
    return true;
  }

  /// Raised by every box that sizes itself by a percentage of a height, and
  /// again for each ancestor it passes through; a box compares it before and
  /// after its content to learn whether anything inside reads its height.
  int percentReads = 0;

  /// Inline runs built and shaped since the engine was made.
  int runsLaidOut = 0;

  /// Paragraphs built for measuring min and max content widths.
  int measuredParagraphs = 0;

  /// Paragraphs built natively to break a run into lines.
  int shapedParagraphs = 0;

  /// Measured paragraphs waiting for the layout that needs them.
  late final MeasuredRuns measured = MeasuredRuns(paragraphs);

  /// What shaping paragraphs taught, so repeated text is shaped once.
  late final ScriptCache scripts = ScriptCache(text.fonts);

  /// Places out-of-flow boxes against their anchors.
  late final AnchorPositioning anchors = AnchorPositioning(this);

  /// Anchored boxes that follow their anchors through scroll boxes, and
  /// those `position-visibility` hides.
  late final AnchorScrolls anchorScrolls = AnchorScrolls(this);

  /// Whether an anchored box is hidden now: [node] is neither painted nor
  /// hit.
  bool anchorHidden(int node) =>
      _anchorsInUse && anchorScrolls.hidden.contains(node);

  bool get _anchorsInUse => anchoredStyles.isNotEmpty;

  /// Breaks plain paragraphs into lines in Dart.
  late final PlainLines plainLines = PlainLines(text);

  /// Called when drawing found a layout that no longer holds, so the host
  /// lays out again; it must not lay out from inside the call.
  void Function()? onLayoutStale;

  /// Counts layout passes; intrinsic sizes are valid within one.
  int pass = 0;

  /// Height of the document after the last layout, margins included.
  double documentHeight = 0;

  /// Width of the widest box after the last layout.
  double documentWidth = 0;

  /// The style [node] is laid out and drawn with: as written, or turned
  /// inside an orthogonal flow (see [WritingModes]).
  ComputedStyle style(int node) {
    var written = styles.styleOf(node);
    // A table works out the borders it and its parts collapse to before
    // any of them is read, whether it is a <table> or a box set to be one.
    final display = written.display;
    final isTable =
        arena.tagAtom[node] == Atoms.table ||
        display == Kw.table ||
        display == Kw.inlineTable;
    if (isTable && !collapsed.isCurrent(node)) {
      table.prepareCollapse(node);
    }
    if (collapsed.inUse) written = collapsed.styleOf(node) ?? written;
    if (anchoredStyles.isNotEmpty) {
      if (anchoredStyles[node] case (
        final id,
        final placed,
      ) when id == arena.styleId[node]) {
        return placed;
      }
    }
    if (!styles.usesVerticalWriting) return written;
    return writing.styleOf(node, written);
  }

  /// Whether the transform properties of [node] act on it: transforms, and
  /// the containment and `will-change` that stand for them, apply to
  /// block-level and atomic inline-level boxes, and Chrome ignores them on
  /// an inline box that wraps text. A box made a block by floating, being
  /// positioned or being an item already has a block display.
  bool transformsBox(int node, ComputedStyle style) {
    if (style.display != Kw.inline || !arena.isElement(node)) return true;
    return measureReplaced(node, style) != null;
  }

  /// The transform of the border box of [node] at ([left], [top]), [width]
  /// by [height], about its `transform-origin` ([TransformStyle.boxTransform]);
  /// `null` when it has none or it does not apply ([transformsBox]).
  TransformMatrix? boxTransform(
    int node,
    ComputedStyle style, {
    required double left,
    required double top,
    required double width,
    required double height,
    TransformList? animated,
  }) {
    if (!style.hasTransform && animated == null) return null;
    if (!transformsBox(node, style)) return null;
    boxTransforms++;
    return style.boxTransform(
      arena.atoms,
      left: left,
      top: top,
      width: width,
      height: height,
      rootFontSize: rootFontSize,
      animated: animated,
    );
  }

  /// Transforms [boxTransform] worked out from their styles since the engine
  /// was made, for tests and profiling.
  int boxTransforms = 0;

  /// The style [node] has before anchor positioning resolves its anchor
  /// functions and picks the position it tries.
  ComputedStyle cascadedStyle(int node) {
    final written = styles.styleOf(node);
    if (!styles.usesVerticalWriting) return written;
    return writing.styleOf(node, written);
  }

  /// The box a fixed box [node] is placed against: the nearest above it
  /// that holds out-of-flow boxes though it may not be positioned (a
  /// transformed or filtered box, [PaintOrder.containsOutOfFlow]), or
  /// [DocumentArena.noNode] for the viewport.
  int fixedContainerOf(int node) {
    final root = rootElement();
    var cursor = arena.flatParent(node);
    while (cursor != DocumentArena.noNode &&
        cursor != root &&
        arena.isElement(cursor)) {
      if (paintOrder.containsOutOfFlow(cursor, style(cursor))) return cursor;
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Whether [node] is a fixed box placed against the viewport, which no
  /// box above it holds ([fixedContainerOf]): it stays in the view as the
  /// page scrolls.
  bool isViewportFixed(int node) =>
      style(node).position == Kw.fixed &&
      fixedContainerOf(node) == DocumentArena.noNode;

  /// The borders of tables whose borders collapse.
  late final CollapsedBorders collapsed = CollapsedBorders(this);

  /// The styles anchored boxes are laid out with, by node, each with the
  /// id of the cascaded style it was made from, so it stops counting when
  /// that style changes.
  final Map<int, (int, ComputedStyle)> anchoredStyles = {};

  /// Boxes whose lines run across their parent's.
  late final WritingModes writing = WritingModes(arena, styles)
    ..baseStyleId = _layoutStyleId;

  int _layoutStyleId(int node) {
    if (!collapsed.inUse) return arena.styleId[node];
    return collapsed.styleIdOf(node);
  }

  /// The lines of `vertical-lr` flows, drawn flipped within their bands.
  late final FlippedLines flippedLines = FlippedLines(this);

  /// How the boxes that mirror their content mirror those placed against
  /// them.
  late final PlacedMirrors placedMirrors = PlacedMirrors(this);

  /// Forgets what layout kept of the nodes from [first] on, which the
  /// document is about to drop to parse its markup again from there
  /// ([DocumentArena.truncate]), and lets their paragraphs go: the nodes
  /// that take their indices are laid out as new ones. It goes over the
  /// dropped nodes alone, not over what the rest of the page keeps.
  void forgetFrom(int first) {
    final end = arena.length;
    for (var node = first; node < end; node++) {
      if (store.runs[node] case final blockRuns?) {
        for (final run in blockRuns) {
          inline.forget(run);
        }
      }
    }
    store.forgetFrom(first, end);
    deferral.forgetFrom(first, end);
    collapsed.forgetFrom(first, end);
    anchorScrolls.forgetFrom(first);
    anchors.lastFitting.removeWhere((node, _) => node >= first);
    scrollOffsets.removeWhere((node, _) => node >= first);
    anchoredStyles.removeWhere((node, _) => node >= first);
    floatsMissed.removeWhere((node) => node >= first);
  }

  /// Drops what layout kept of [node] and of the boxes holding it, after
  /// something inside changed that they were measured without, as the
  /// generated boxes of elements styled while layout ran.
  void forgetUp(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      store.ensure(cursor + 1);
      store.cacheFlags[cursor] = 0;
      store.intrinsicStamp[cursor] = 0;
      store.intrinsicCleanEpoch[cursor] = 0;
      store.contentMinStamp[cursor] = 0;
      store.contentMinCleanEpoch[cursor] = 0;
      store.replacedStamp[cursor] = 0;
      store.replacedCleanEpoch[cursor] = 0;
      cursor = arena.flatParent(cursor);
    }
  }

  void _restyled(int node, int oldStyleId, int newStyleId) {
    forgetTextOf(node, oldStyleId, newStyleId);
    _dropBoxOnNewDisplay(node, oldStyleId, newStyleId);
  }

  /// Clears the box of [node] when its display type changed, as a page
  /// loaded with the new style has it: an element laid out as another kind
  /// of box, or not at all, kept the one it had, which an inline element or
  /// one not shown never writes over. One no longer shown clears the boxes
  /// inside it too.
  void _dropBoxOnNewDisplay(int node, int oldStyleId, int newStyleId) {
    final pool = styles.pool;
    final display = pool[newStyleId].display;
    if (display == pool[oldStyleId].display) return;
    // Before the first layout there is no box to clear.
    if (pass == 0 || !arena.isElement(node)) return;
    store.ensure(arena.length);
    _dropBox(node);
    if (display != Kw.none) return;
    for (final inside in arena.descendants(node)) {
      _dropBox(inside);
    }
  }

  void _dropBox(int node) {
    arena.layoutBoxes.fillRange(node * 4, node * 4 + 4, 0);
    store
      ..offsetX[node] = 0
      ..offsetY[node] = 0;
  }

  /// Lets go of the shaped and recorded text of the runs that show [node]
  /// when its style changed in a way text shows: they hold its old colour,
  /// font and decoration. Their lines stay; a change that moves them raises
  /// the layout flag too.
  void forgetTextOf(int node, int oldStyleId, int newStyleId) {
    final pool = styles.pool;
    if (pool[oldStyleId].drawsTextLike(pool[newStyleId])) return;
    final before = pool[oldStyleId];
    final after = pool[newStyleId];
    // Decorations reach the text of the blocks inside too.
    final decorates =
        before.decorationLine != after.decorationLine ||
        (after.decorationLine != 0 && !before.decoratesLike(after));
    if (decorates && arena.isElement(node)) _forgetTextInside(node);
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (store.runs[cursor] case final runs?) {
        for (final run in runs) {
          inline.forget(run);
        }
      }
      if (cursor != node && !arena.isElement(cursor)) return;
      final display = style(cursor).display;
      final drawnAbove = display == Kw.inline || display == Kw.contents;
      if (!drawnAbove) return;
      cursor = arena.flatParent(cursor);
    }
  }

  /// The height of the line of text a control shows and its baseline
  /// below the line's top.
  (double, double) controlTextMetrics(int node, ComputedStyle style) {
    final kind = replaced.controlKind(arena, node) ?? ControlKind.field;
    final line = controls.textLine(kind, style);
    return (line.height, line.baseline);
  }

  /// The height of one line of text in [style].
  double fontHeight(ComputedStyle style) => style.lineHeightPx;

  double x(int node) => arena.layoutBoxes[node * 4];
  double y(int node) => arena.layoutBoxes[node * 4 + 1];
  double width(int node) => arena.layoutBoxes[node * 4 + 2];
  double height(int node) => arena.layoutBoxes[node * 4 + 3];

  void setPosition(int node, double x, double y) {
    arena.layoutBoxes[node * 4] = x;
    arena.layoutBoxes[node * 4 + 1] = y;
  }

  void setSize(int node, double width, double height) {
    arena.layoutBoxes[node * 4 + 2] = width;
    arena.layoutBoxes[node * 4 + 3] = height;
  }

  /// The top and bottom of the content box of [node] in its own frame, which
  /// what it holds is mirrored across when it writes the other way along
  /// the page than the box it stands in.
  (double, double) contentSpan(int node) {
    final metrics = BoxMetrics(style(node), width(node), units);
    return (
      metrics.borderTop + metrics.paddingTop,
      height(node) - metrics.borderBottom - metrics.paddingBottom,
    );
  }

  /// What the content of [node] is mirrored across, in its own frame, as the
  /// sums of the two edges a point is reflected between: along the blocks
  /// (top and bottom) when the box stacks its lines from the other side
  /// than the flow it stands in, along the lines (left and right) when its
  /// lines run the other way. A side the box does not mirror is `null`.
  /// Boxes placed against it mirror across its padding box rather than its
  /// content box.
  ({double? block, double? lines}) mirrorSums(
    int node, {
    bool padding = false,
  }) {
    final blocks = writing.mirrorsContent(node);
    final along = writing.reversesLines(node);
    if (!blocks && !along) return (block: null, lines: null);
    final metrics = BoxMetrics(style(node), width(node), units);
    final inner = switch (padding) {
      true => 0.0,
      false => 1.0,
    };
    final block = switch (blocks) {
      true =>
        metrics.borderTop +
            height(node) -
            metrics.borderBottom +
            inner * (metrics.paddingTop - metrics.paddingBottom),
      false => null,
    };
    final lines = switch (along) {
      true =>
        metrics.borderLeft +
            width(node) -
            metrics.borderRight +
            inner * (metrics.paddingLeft - metrics.paddingRight),
      false => null,
    };
    return (block: block, lines: lines);
  }

  /// [rect], in the frame of the content of [node], mirrored as [node]
  /// mirrors what it holds.
  ui.Rect mirrored(int node, ui.Rect rect, {bool padding = false}) {
    final (:block, :lines) = mirrorSums(node, padding: padding);
    return ui.Rect.fromLTRB(
      switch (lines) {
        final sum? => sum - rect.right,
        null => rect.left,
      },
      switch (block) {
        final sum? => sum - rect.bottom,
        null => rect.top,
      },
      switch (lines) {
        final sum? => sum - rect.left,
        null => rect.right,
      },
      switch (block) {
        final sum? => sum - rect.top,
        null => rect.bottom,
      },
    );
  }

  /// The border box of [node] in document coordinates, including
  /// `position: relative` shifts along the way.
  ui.Rect borderBoxInDocument(int node) =>
      rectInDocument(node, ui.Rect.fromLTWH(0, 0, width(node), height(node)));

  /// Where [node] sits in the document from the positions layout stored
  /// alone, as the boxes it stands in lay it out, without the turning and
  /// mirroring they do to what they hold, or the scroll of any of them.
  (double, double) layoutOrigin(int node) {
    // A node made since the last layout has no lanes in the store yet.
    store.ensure(arena.length);
    var left = 0.0;
    var top = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      left += x(cursor) + store.offsetX[cursor];
      top += y(cursor) + store.offsetY[cursor];
      cursor = arena.flatParent(cursor);
    }
    return (left, top);
  }

  /// [rect], in the frame of [node]'s border box, in the document: or in
  /// the frame its content is laid out in, with [inContent], which differs
  /// for the root of an orthogonal flow, whose content is laid out turned.
  ui.Rect rectInDocument(int node, ui.Rect rect, {bool inContent = false}) {
    store.ensure(arena.length);
    if (!writing.inUse) {
      var left = rect.left;
      var top = rect.top;
      var cursor = node;
      while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
        left += x(cursor) + store.offsetX[cursor];
        top += y(cursor) + store.offsetY[cursor];
        cursor = arena.flatParent(cursor);
        // Content inside a scrolled box has moved the other way.
        if (cursor != DocumentArena.noNode &&
            scrollOffsets.containsKey(cursor)) {
          final scroll = scrollOf(cursor);
          left -= scroll.dx;
          top -= scroll.dy;
        }
      }
      return ui.Rect.fromLTWH(left, top, rect.width, rect.height);
    }
    var result = rect;
    var cursor = node;
    var turnsOwn = inContent;
    var placedAgainst = DocumentArena.noNode;
    // The scroll of the root of an orthogonal flow moves its content in the
    // frame the box stands in, once it is turned back.
    var rootScroll = ui.Offset.zero;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (turnsOwn && writing.isRoot(cursor)) {
        result = writing.toPhysical(
          cursor,
          result,
          width(cursor),
          height(cursor),
        );
      }
      if (rootScroll != ui.Offset.zero) {
        result = result.translate(-rootScroll.dx, -rootScroll.dy);
        rootScroll = ui.Offset.zero;
      }
      if (turnsOwn) {
        // A box placed against a containing block is not mirrored with the
        // boxes between them, only with the block it is placed against.
        final passes = placedAgainst != DocumentArena.noNode;
        final meets = placedAgainst == cursor;
        if (!passes || meets) {
          result = mirrored(cursor, result, padding: meets);
        }
        if (meets) placedAgainst = DocumentArena.noNode;
      }
      turnsOwn = true;
      result = result.translate(
        x(cursor) + store.offsetX[cursor],
        y(cursor) + store.offsetY[cursor],
      );
      final parent = arena.flatParent(cursor);
      if (style(cursor).position == Kw.fixed && isViewportFixed(cursor)) {
        // A fixed box is placed against the viewport, and stored as far from
        // the layout origin of its parent as that is from the viewport, so
        // the boxes around it, which turn and mirror what they hold, have
        // nothing to say about where it stands.
        final (originX, originY) = layoutOrigin(parent);
        return result.translate(originX, originY);
      }
      result = flippedLines.placeOnFlippedLine(cursor, parent, result);
      if (style(cursor).position == Kw.absolute) {
        placedAgainst = writing.containerOf(cursor);
      }
      cursor = parent;
      // Content inside a scrolled box has moved the other way.
      if (cursor != DocumentArena.noNode && scrollOffsets.containsKey(cursor)) {
        final scroll = scrollOf(cursor);
        switch (writing.isRoot(cursor)) {
          case true:
            rootScroll = scroll;
          case false:
            result = result.translate(-scroll.dx, -scroll.dy);
        }
      }
    }
    return result;
  }

  /// Lays out the document for a viewport and returns the content height.
  /// Boxes whose inputs did not change keep their previous layout. Block
  /// boxes that start below [until] and were not laid out before get an
  /// estimated height (see [ViewportDeferral]); with a [target], everything
  /// that places and sizes it is laid out exactly first.
  double layoutDocument(
    double viewportWidth,
    double viewportHeight, {
    double until = double.infinity,
    int target = DocumentArena.noNode,
  }) {
    // Elements styled as layout reaches them get their generated boxes
    // after the pass, so the tree does not grow under it.
    styles.holdNewBoxes = true;
    final anchoring = switch (scrollOffsets.isEmpty) {
      true => null,
      false => _anchoring..hold(),
    };
    try {
      var result = _layoutDocument(
        viewportWidth,
        viewportHeight,
        until: until,
        target: target,
      );
      if (floatsMissed.isEmpty) return result;
      // Floats are tracked from the first one styled; what holds one met
      // before that is laid out again, the rest comes from the cache.
      floatsMissed.forEach(forgetUp);
      floatsMissed.clear();
      result = _layoutDocument(
        viewportWidth,
        viewportHeight,
        until: until,
        target: target,
      );
      floatsMissed.clear();
      return result;
    } finally {
      styles.holdNewBoxes = false;
      anchoring?.restore();
      collapsed.endPass();
    }
  }

  late final ScrollAnchoring _anchoring = ScrollAnchoring(this);

  /// Blocks that met a float before any float context existed, because the
  /// float was the first one styled and styling ran under the pass.
  final List<int> floatsMissed = [];

  double _layoutDocument(
    double viewportWidth,
    double viewportHeight, {
    required double until,
    required int target,
  }) {
    if (viewportWidth != this.viewportWidth ||
        viewportHeight != this.viewportHeight) {
      store.invalidateAll();
    }
    this.viewportWidth = viewportWidth;
    this.viewportHeight = viewportHeight;
    store.ensure(arena.length);
    pass++;
    _beginBudget();
    documentHeight = 0;
    documentWidth = viewportWidth;
    final root = rootElement();
    if (root == DocumentArena.noNode) return 0;
    measured.clear();
    rootFontSize = style(root).fontSize;
    // A page written down is laid out whole: its turned frame runs across
    // the view, where the deferral, which follows the view down, cannot
    // tell what is in sight.
    final turnsPage = writing.inUse && writing.isRoot(root);
    deferral.beginPass(
      until: switch (turnsPage) {
        true => double.infinity,
        false => until,
      },
      target: target,
    );
    // A gutter kept for the view's scrollbar narrows what the root has.
    block.layout(
      root,
      viewWidth,
      containingHeight: viewportHeight,
      isRoot: true,
    );
    pageTurned = turnsPage;
    _placeTurnedPage(root);
    acrossAtLayout = scrolledAcross;
    store.offsetX[root] = 0;
    store.offsetY[root] = 0;
    deferral.beginOutOfFlow();
    block.refreshOverflowAbove(absolute.layoutAll(root));
    foreignObjects.layoutAll();
    deferral.endPass();
    measured.clear();
    final topMargin = store.marginTop[root];
    final bottomMargin = store.marginBottom[root];
    // Content that overflows the root, such as a body taller than a
    // `height: 100%` html, is still part of what the page scrolls over.
    documentHeight = math.max(
      topMargin + height(root) + bottomMargin,
      topMargin + store.overflowBottom[root],
    );
    // What overflows the root to the right is part of the page it scrolls
    // across, as a table wider than the view is.
    documentWidth = math.max(
      math.max(
        documentWidth,
        store.marginLeft[root] + width(root) + store.marginRight[root],
      ),
      store.marginLeft[root] + store.overflowRight[root],
    );
    _placeTurnedPage(root);
    return documentHeight;
  }

  /// Whether the page is written down from its root, so it scrolls across
  /// rather than down.
  bool pageTurned = false;

  /// How far the page is scrolled across, as `scrollX` counts: from 0 at its
  /// start, negative to the left for lines stacking from the right,
  /// positive to the right otherwise.
  double scrolledAcross = 0;

  /// What [scrolledAcross] was when the boxes that stand against the view,
  /// the fixed ones, were last placed.
  double acrossAtLayout = 0;

  /// The least and most [scrolledAcross] reaches.
  (double, double) get acrossRange {
    final root = rootElement();
    if (root == DocumentArena.noNode) return (0, 0);
    final beyond = math.max(0.0, documentWidth - viewportWidth);
    if (!pageTurned) return (0, beyond);
    return switch (writing.stacksFromRight(root)) {
      true => (-beyond, 0),
      false => (0, beyond),
    };
  }

  /// Scrolls the page across by [delta] as `scrollX` counts, moving its
  /// root; answers whether it moved.
  bool scrollAcross(double delta) => scrollAcrossTo(scrolledAcross + delta);

  /// Scrolls the page across to [x] as `scrollX` counts, within what it
  /// reaches; answers whether it moved.
  bool scrollAcrossTo(double x) {
    final root = rootElement();
    if (root == DocumentArena.noNode) return false;
    final (least, most) = acrossRange;
    final next = x.clamp(least, most);
    if (next == scrolledAcross) return false;
    scrolledAcross = next;
    _placeTurnedPage(root);
    return true;
  }

  /// Puts the root of the page where its scroll across shows it: lines
  /// stacking from the right start a page written down at the right edge of
  /// the view, what does not fit lying to the left of it. A page that is not
  /// turned stands at the root's margins, as Chrome puts it, so a
  /// `margin-top` on `html` moves the whole page down.
  void _placeTurnedPage(int root) {
    final (least, most) = acrossRange;
    scrolledAcross = scrolledAcross.clamp(least, most);
    final (start, top) = switch (pageTurned) {
      true => (
        switch (writing.stacksFromRight(root)) {
          true => viewportWidth - width(root),
          false => 0.0,
        },
        0.0,
      ),
      false => (store.marginLeft[root], store.marginTop[root]),
    };
    setPosition(root, start - scrolledAcross, top);
  }

  /// The min-content and max-content widths of the whole page, the root's
  /// margins included: what a box sized to fit the page around it reads,
  /// as Chrome's shrink-to-fit reads a box's content. Percentages count as
  /// nothing, as for any intrinsic width, and viewport units measure
  /// against the viewport of the last pass.
  ///
  /// It is a pass of its own, so no width measured in the pass before, and
  /// edited since, is taken as fresh. A box clean since an earlier measure
  /// keeps it, so a caller measures before each pass that lays out an
  /// edit, or a box measured before the edit and laid out after it is
  /// taken as unchanged.
  (double, double) documentWidths() {
    final root = rootElement();
    if (root == DocumentArena.noNode) return (0, 0);
    store.ensure(arena.length);
    pass++;
    styles.holdNewBoxes = true;
    try {
      final rootStyle = style(root);
      rootFontSize = rootStyle.fontSize;
      final margins = BoxMetrics(rootStyle, 0, units).marginWidth;
      return (
        intrinsic.minContent(root) + margins,
        intrinsic.maxContent(root) + margins,
      );
    } finally {
      styles.holdNewBoxes = false;
      measured.clear();
      collapsed.endPass();
    }
  }

  /// The `html` element, or the first element under the document.
  int rootElement() {
    if (arena.length == 0) return DocumentArena.noNode;
    var child = arena.flatFirstChild(0);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) return child;
      child = arena.flatNextSibling(child);
    }
    return DocumentArena.noNode;
  }

  /// Children of [node] in order, with `display: contents` elements replaced
  /// by their own children. With [split], for block flow, an inline element
  /// that holds a block is replaced by its children too, as a browser splits
  /// it around the block: what comes after the block shares a line with what
  /// follows the inline; [splitInto] collects the inlines split.
  List<int> flowChildren(int node, {bool split = false, List<int>? splitInto}) {
    final result = <int>[];
    _collect(node, result, split, splitInto);
    return result;
  }

  /// Whether [node] is an inline element that holds a block, so block flow
  /// splits it around the block.
  bool splitsAroundBlock(int node) =>
      arena.isElement(node) &&
      style(node).display == Kw.inline &&
      _hasBlockDescendant(node);

  void _collect(int node, List<int> into, bool split, List<int>? splitInto) {
    final before = switch (arena.pseudoNodes.isEmpty) {
      true => DocumentArena.noNode,
      false => arena.pseudoOf(node, before: true),
    };
    if (before != DocumentArena.noNode) into.add(before);
    // Text a closed details holds is hidden with the rest of its content.
    final hidesText =
        arena.tagAtom[node] == Atoms.details &&
        !arena.hasAttribute(node, _openAtom);
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final isText = arena.tagAtom[child] == Atoms.text && !hidesText;
      final isElement = arena.isElement(child);
      final isContents = isElement && style(child).display == Kw.contents;
      final splits = split && !isContents && splitsAroundBlock(child);
      // A box that is not laid out itself, such as a table body, has its
      // flag cleared as its children are taken: one left raised would stop
      // a later change below it from reaching the box that lays them out.
      if (isContents) arena.dirtyFlags[child] &= ~DirtyFlags.layout;
      if (isContents || splits) _collect(child, into, split, splitInto);
      if (splits) splitInto?.add(child);
      if (isText || (isElement && !isContents && !splits)) into.add(child);
      child = arena.flatNextSibling(child);
    }
    if (arena.pseudoNodes.isEmpty) return;
    final after = arena.pseudoOf(node, before: false);
    if (after != DocumentArena.noNode) into.add(after);
  }

  /// The index of the first of [children] from [index] on that is neither
  /// out of flow nor skipped, or the length of [children]: out-of-flow boxes
  /// right before inline content stand on the line it starts.
  int pastOutOfFlow(List<int> children, int index) {
    var at = index;
    while (at < children.length) {
      final kind = classify(children[at]);
      if (kind != FlowKind.outOfFlow && kind != FlowKind.skip) break;
      at++;
    }
    return at;
  }

  FlowKind classify(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text) return FlowKind.inline;
    if (!arena.isElement(node)) return FlowKind.skip;
    final computed = style(node);
    if (computed.isDisplayNone) return FlowKind.skip;
    if (computed.isOutOfFlow) return FlowKind.outOfFlow;
    if (computed.isFloat) return FlowKind.floated;
    return switch (computed.display) {
      Kw.inline => switch (_hasBlockDescendant(node)) {
        true => FlowKind.block,
        false => FlowKind.inline,
      },
      Kw.inlineBlock ||
      Kw.inlineFlex ||
      Kw.inlineGrid ||
      Kw.inlineTable => FlowKind.inline,
      // A picture or a form control is no part of a table: as a row or a
      // cell it stands in its line, as Chrome lays it out.
      Kw.tableRow || Kw.tableCell
          when measureReplaced(node, computed) != null =>
        FlowKind.inline,
      _ => FlowKind.block,
    };
  }

  /// Whether [node] is an `<object>` that shows its picture in place of its
  /// fallback content: its `data` names one and it loaded.
  bool showsObjectPicture(int node) =>
      arena.isElement(node) &&
      ReplacedSizes.objectPicture(arena, node) != null &&
      measureReplaced(node, style(node)) != null;

  bool _hasBlockDescendant(int node) {
    // A picture shows none of its children: an `<object>` that shows its
    // picture holds no block, whatever fallback content it has.
    if (showsObjectPicture(node)) return false;
    // Generated boxes count as children: a `::before` that is a block
    // splits its inline as an element would.
    if (arena.pseudoNodes.isNotEmpty) {
      for (final before in const [true, false]) {
        final pseudo = arena.pseudoOf(node, before: before);
        if (pseudo != DocumentArena.noNode && _isBlockInside(pseudo)) {
          return true;
        }
      }
    }
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) && _isBlockInside(child)) return true;
      child = arena.flatNextSibling(child);
    }
    return false;
  }

  /// Whether the element [child] of an inline is a block in its flow, or an
  /// inline that holds one.
  bool _isBlockInside(int child) {
    final computed = style(child);
    if (computed.isDisplayNone || computed.isOutOfFlow) return false;
    final display = computed.display;
    final inlineLevel =
        display == Kw.inline ||
        display == Kw.inlineBlock ||
        display == Kw.inlineFlex ||
        display == Kw.inlineGrid ||
        display == Kw.inlineTable;
    if (!inlineLevel) return true;
    return display == Kw.inline && _hasBlockDescendant(child);
  }

  /// Whether [node] runs on with the text around it in one anonymous item
  /// of a flex or grid container: text, and a `<br>` whatever its display,
  /// as Chrome joins them.
  bool joinsAnonymousItem(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text || tag == Atoms.br) return true;
    // Only an old flexible box (`-webkit-box`) keeps inline children
    // inline: they run on in its anonymous boxes.
    if (!arena.isElement(node)) return false;
    return switch (style(node).display) {
      Kw.inline ||
      Kw.inlineBlock ||
      Kw.inlineFlex ||
      Kw.inlineGrid ||
      Kw.inlineTable => true,
      _ => false,
    };
  }

  /// The in-flow items of the flex or grid container [node]: an element
  /// alone, or a run of text and `<br>`s, never one of only white space.
  List<List<int>> anonymousItems(int node) {
    final groups = <List<int>>[];
    List<int>? open;
    final legend = borderLegend(node);
    for (final child in flowChildren(node)) {
      final kind = classify(child);
      final skipped = kind == FlowKind.skip || kind == FlowKind.outOfFlow;
      if (skipped || child == legend) continue;
      if (!joinsAnonymousItem(child)) {
        open = null;
        groups.add([child]);
        continue;
      }
      if (open != null) {
        open.add(child);
        continue;
      }
      if (isBlankItemText(child)) continue;
      final group = [child];
      open = group;
      groups.add(group);
    }
    return groups;
  }

  /// The legend the fieldset [node] shows in its border: its first legend
  /// child that is neither floated nor positioned out of flow, or none.
  int renderedLegend(int node) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) && arena.tagAtom[child] == Atoms.legend) {
        final style = this.style(child);
        final shown =
            !style.isDisplayNone && !style.isFloat && !style.isOutOfFlow;
        if (shown) return child;
      }
      child = arena.flatNextSibling(child);
    }
    return DocumentArena.noNode;
  }

  /// The legend a fieldset laid out as a flex or grid container shows in
  /// its border rather than among its items, as Chrome lays it out, or
  /// none for any other box.
  int borderLegend(int node) {
    if (arena.tagAtom[node] != Atoms.fieldset) return DocumentArena.noNode;
    return switch (style(node).display) {
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => renderedLegend(
        node,
      ),
      _ => DocumentArena.noNode,
    };
  }

  /// Whether [style] contains the size of its box, as `contain: size` or
  /// `strict` asks, or, with [inline], its width only, as `inline-size`
  /// does too: the box is sized as if it held nothing on those axes.
  bool containsSize(ComputedStyle style, {bool inline = false}) {
    if (skipsContents(style)) return true;
    final atom = style.rawAtom(Prop.contain);
    if (atom < 0) return false;
    final words = _containWords[atom] ??= arena.atoms
        .resolve(atom)
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .toSet();
    if (words.contains('size') || words.contains('strict')) return true;
    return inline && words.contains('inline-size');
  }

  final Map<int, Set<String>> _containWords = {};

  /// Whether [style] contains the layout or the paint of its box, as
  /// `contain: layout`, `paint`, `content` or `strict` and a
  /// `content-visibility` of `auto` or `hidden` do, which gives it a
  /// formatting context of its own.
  bool containsLayout(ComputedStyle style) {
    switch (style.keywordOf(Prop.contentVisibility)) {
      case Kw.auto || Kw.hidden:
        return true;
    }
    final atom = style.rawAtom(Prop.contain);
    if (atom < 0) return false;
    final words = _containWords[atom] ??= arena.atoms
        .resolve(atom)
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .toSet();
    return words.contains('layout') ||
        words.contains('paint') ||
        words.contains('content') ||
        words.contains('strict');
  }

  /// Whether [style] skips the contents of its box, as
  /// `content-visibility: hidden` does: they are neither drawn nor sized.
  static bool skipsContents(ComputedStyle style) =>
      style.keywordOf(Prop.contentVisibility) == Kw.hidden;

  /// The size a box that contains its size takes along [prop],
  /// `contain-intrinsic-width` or `-height`, as if its content were that
  /// size: 0 for `none`.
  static double intrinsicSizeOf(ComputedStyle style, int prop) =>
      switch (style.kindOf(prop)) {
        ValueKind.length => style.pxOf(prop),
        _ => 0,
      };

  /// Whether [node] is text of only white space that a flex or grid
  /// container passes over: any but the text a `::before` or `::after` box
  /// generates, of which Chrome makes an item even when it is empty.
  bool isBlankItemText(int node) =>
      isBlankText(node) && !arena.isPseudo(arena.parentIdx[node]);

  /// Whether [node] is text of only white space, which a flex or grid
  /// container never turns into an item, whatever `white-space` says.
  bool isBlankText(int node) {
    if (arena.tagAtom[node] != Atoms.text) return false;
    final text = arena.textOf(node);
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      final isSpace =
          unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C;
      if (!isSpace) return false;
    }
    return true;
  }

  /// Whether [node] is a text node holding only collapsible whitespace.
  /// The text of the text node [node] its lines show: all of it but the
  /// first letter a `::first-letter` box shows in its place.
  String laidText(int node) {
    final text = arena.textOf(node);
    if (arena.textCuts.isEmpty) return text;
    final cut = arena.textCuts[node];
    if (cut == null) return text;
    return text.substring(math.min(cut, text.length));
  }

  bool isCollapsibleBlank(int node) {
    if (arena.tagAtom[node] != Atoms.text) return false;
    if (!arena.isBlankText(node)) return false;
    final keepsSpace = switch (style(node).whiteSpace) {
      Kw.pre || Kw.preWrap || Kw.breakSpaces => true,
      _ => false,
    };
    return !keepsSpace;
  }

  /// The pixels of the screen this document is laid out for, in which
  /// lengths are kept and fonts rounded.
  DeviceUnits get units => text.units;

  /// How many pixels of the screen stand for one CSS pixel. Chrome lays
  /// out in the screen's pixels, rounding fonts and lengths there, so the
  /// page is laid out again when it changes; what was measured and
  /// recorded for another screen is let go.
  double get deviceScale => text.deviceScale;
  set deviceScale(double value) {
    if (value <= 0 || value == text.deviceScale) return;
    text.deviceScale = value;
    // Text measured at another scale is as stale as text measured in other
    // fonts.
    text.fonts.version++;
    store.invalidateAll();
    pictures.clear();
    shadowPictures.clear();
  }

  /// Lets go of text measured in the fonts the platform had before: a face
  /// it loaded since, such as the emoji font a browser fetches for a page
  /// that shows emoji, draws characters that showed as boxes.
  void fontsChanged() {
    text.fonts.version++;
    store.invalidateAll();
    pictures.clear();
    shadowPictures.clear();
  }

  void _forgetTextInside(int node) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (store.runs[child] case final runs?) {
        for (final run in runs) {
          inline.forget(run);
        }
      }
      if (arena.isElement(child)) _forgetTextInside(child);
      child = arena.flatNextSibling(child);
    }
  }

  /// Releases native resources.
  void dispose() {
    paragraphs.clear();
    pictures.clear();
    shadowPictures.clear();
  }
}
