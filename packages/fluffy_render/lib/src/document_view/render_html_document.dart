import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_highlight.dart';
import 'package:fluffy_render/src/document_view/document_outline.dart';
import 'package:fluffy_render/src/document_view/document_range.dart';
import 'package:fluffy_render/src/document_view/document_rest.dart';
import 'package:fluffy_render/src/document_view/document_selection_delegate.dart';
import 'package:fluffy_render/src/document_view/document_semantics.dart';
import 'package:fluffy_render/src/document_view/document_source.dart';
import 'package:fluffy_render/src/document_view/document_table.dart';
import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/document_view/editing/editing.dart';
import 'package:fluffy_render/src/document_view/highlight_style.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:fluffy_render/src/document_view/slot_sizes.dart';
import 'package:fluffy_render/src/document_view/text_piece.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/paint/paint.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Where a widget standing in for an element is, and how it was laid out.
class HtmlSlotParentData extends ContainerBoxParentData<RenderBox> {
  /// The element the widget stands in for.
  int node = DocumentArena.noNode;

  HtmlSlotPlacement placement = HtmlSlotPlacement.block;

  /// Whether the element is shown: not under `display: none` or a closed
  /// `<details>`.
  bool shown = false;

  BoxConstraints? _laidOutWith;
  Size? _laidOutSize;

  /// The size an inline widget wants with the width of the page to grow in.
  Size? _ownSize;
  double? _baseline;
}

/// A [FluffyDocument] laid out as tall as it is, as text is: the page at
/// the width it is given, with host widgets in place of the elements they
/// stand for, links that call back, and the text cursor over text.
///
/// At rest it keeps the picture it drew and lets a small page's document go
/// ([DocumentSource.releasable]); the next layout, link test or selection
/// makes it again.
class RenderHtmlDocument extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, HtmlSlotParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, HtmlSlotParentData>
    implements
        MouseTrackerAnnotation,
        SlotLayouter,
        TextPieceHost,
        SelectionOrder {
  RenderHtmlDocument({
    required DocumentSource source,
    this.onLinkTap,
    double viewportHeight = 600,
    SelectionRegistrar? registrar,
    DocumentSelectionDelegate? selectionDelegate,
    Color selectionColor = const Color(0x663390FF),
    bool fitContent = false,
  }) : _source = source,
       _viewportHeight = viewportHeight,
       _fitContent = fitContent,
       _registrar = registrar,
       _selectionDelegate = selectionDelegate {
    source.slotSizes.layouter = this;
    selectionDelegate?.order = this;
    _selectionPaint.color = selectionColor;
    _tap = TapGestureRecognizer(debugOwner: this)..onTap = _tapped;
    _across =
        HorizontalDragGestureRecognizer(
            debugOwner: this,
            supportedDevices: const {PointerDeviceKind.trackpad},
          )
          ..onUpdate = _draggedAcross
          ..onEnd = (_) => _acrossNode = null;
  }

  DocumentSource _source;
  HtmlPainter? _painter;
  var _painterGeneration = -1;
  late final TapGestureRecognizer _tap;

  /// Takes a trackpad's swipe across a box that scrolls across.
  late final HorizontalDragGestureRecognizer _across;

  /// The box a trackpad swipe scrolls, while it lasts.
  int? _acrossNode;

  DocumentSource get source => _source;

  set source(DocumentSource value) {
    if (identical(value, _source)) return;
    if (attached) _unlisten();
    if (identical(_source.slotSizes.layouter, this)) {
      _source.slotSizes.layouter = null;
    }
    _source = value..slotSizes.layouter = this;
    _widths = null;
    _dropPainter();
    if (attached) _listen();
    _resetSelection();
    _laidOut = false;
    _pictureStale = true;
    _stableTop = 0;
    _keptBefore = 0;
    _shownText = null;
    markNeedsLayout();
  }

  /// The document, made again from the markup if it was let go of.
  FluffyDocument get document {
    final document = _source.document;
    if (_painterGeneration != _source.generation) {
      _painter?.dispose();
      _painter = _newPainter(document);
      _painterGeneration = _source.generation;
    }
    return document;
  }

  HtmlPainter get _livePainter {
    document;
    return _painter ?? _newPainter(document);
  }

  /// A painter that draws the thin bar of a box that scrolls across, such
  /// as a table too wide for the page, in a gray any background shows.
  static HtmlPainter _newPainter(FluffyDocument document) =>
      HtmlPainter(document, scrollbarColor: const Color(0x80888888));

  void _dropPainter() {
    _painter?.dispose();
    _painter = null;
    _painterGeneration = -1;
  }

  /// Called with the `href` of a link that was tapped.
  void Function(String href)? onLinkTap;

  /// The height `vh` units and percentages of the page measure against.
  double _viewportHeight;

  double get viewportHeight => _viewportHeight;

  set viewportHeight(double value) {
    if (value == _viewportHeight) return;
    _viewportHeight = value;
    _contentChanged = true;
    _widths = null;
    _keptBefore = 0;
    markNeedsLayout();
  }

  void _listen() {
    _source.addListener(_sourceChanged);
    _source.repaints.addListener(_repainted);
    PaintingBinding.instance.systemFonts.addListener(_systemFontsChanged);
  }

  void _unlisten() {
    _source.removeListener(_sourceChanged);
    _source.repaints.removeListener(_repainted);
    PaintingBinding.instance.systemFonts.removeListener(_systemFontsChanged);
  }

  /// Lays the page out again in the fonts the platform loaded, as Flutter's
  /// own text does: on the web, characters no font had draw once the
  /// fallback face the engine fetched for them arrives.
  void _systemFontsChanged() {
    if (_source.isLoaded) _source.document.layout.fontsChanged();
    _contentChanged = true;
    _widths = null;
    _keptBefore = 0;
    _pictureStale = true;
    markNeedsLayout();
  }

  void _sourceChanged() {
    _notePatch(_source.patchedNodes);
    _keptBefore = math.min(_keptBefore, _source.changedFrom);
    _contentChanged = true;
    _widths = null;
    _pictureStale = true;
    markNeedsLayout();
  }

  void _repainted() {
    _pictureStale = true;
    _stableTop = 0;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _unlisten();
    _cancelRelease();
    super.detach();
  }

  @override
  void dispose() {
    _handOverRest();
    _dropPieces();
    if (identical(_selectionDelegate?.order, this)) {
      _selectionDelegate?.order = null;
    }
    _tap.dispose();
    _across.dispose();
    _dropPainter();
    _dropBands();
    _cancelRelease();
    if (identical(_source.slotSizes.layouter, this)) {
      _source.slotSizes.layouter = null;
    }
    super.dispose();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is HtmlSlotParentData) return;
    child.parentData = HtmlSlotParentData();
  }

  // Slots.

  final Map<int, RenderBox> _slots = {};
  var _layingOut = false;
  var _width = 0.0;

  RenderBox? _slotOf(int node) => _slots[node];

  HtmlSlotParentData _dataOf(RenderBox child) =>
      child.parentData as HtmlSlotParentData;

  /// Lays [child] out under [constraints] and remembers how, so a change of
  /// its size later is seen.
  Size _layOutSlot(RenderBox child, BoxConstraints constraints) {
    final data = _dataOf(child);
    // Layout asks only while this object lays out; between, it has what
    // the widget measured last.
    if (!_layingOut) return data._laidOutSize ?? Size.zero;
    child.layout(constraints, parentUsesSize: true);
    data
      .._laidOutWith = constraints
      .._laidOutSize = child.size
      .._baseline = null;
    return child.size;
  }

  @override
  ReplacedBox? measureSlot(int node) {
    final child = _slotOf(node);
    if (child == null) return null;
    final data = _dataOf(child);
    if (data.placement == HtmlSlotPlacement.block) {
      final height = data._laidOutSize?.height ?? 0;
      return (width: 0, height: height, ratio: false);
    }
    if (_measuringWidths) return _slotAtMaxContent(child, data);
    if (_layingOut) {
      data._ownSize = _layOutSlot(child, BoxConstraints(maxWidth: _width));
    }
    final size = data._ownSize ?? Size.zero;
    return (width: size.width, height: size.height, ratio: false);
  }

  @override
  bool isBlockSlot(int node) => switch (_slotOf(node)) {
    final child? => _dataOf(child).placement == HtmlSlotPlacement.block,
    null => false,
  };

  @override
  double? slotHeightAt(int node, double width) {
    final child = _slotOf(node);
    if (child == null) return null;
    final data = _dataOf(child);
    if (data.placement != HtmlSlotPlacement.block) {
      if (_measuringWidths) return null;
      return _layOutSlot(child, _inlineConstraints(data, width)).height;
    }
    return _layOutSlot(child, BoxConstraints.tightFor(width: width)).height;
  }

  /// How an inline widget is laid out in a box whose content is [width]
  /// wide: as it wants, unless CSS gave the box another width, such as a
  /// `max-width: 100%` in the cell of a table.
  BoxConstraints _inlineConstraints(HtmlSlotParentData data, double width) {
    final own = data._ownSize;
    if (own == null || (width - own.width).abs() < _sameWidth) {
      return BoxConstraints(maxWidth: _width);
    }
    // One that is cut down may still want less later, and is asked again.
    if (width < own.width) return BoxConstraints(maxWidth: width);
    return BoxConstraints.tightFor(width: width);
  }

  /// Layout rounds widths to 1/64 of a pixel, which must not wrap the text
  /// of a widget.
  static const double _sameWidth = 0.05;

  @override
  double? slotBaseline(int node) {
    final child = _slotOf(node);
    if (child == null) return null;
    final data = _dataOf(child);
    if (data.placement != HtmlSlotPlacement.inline) return null;
    if (data._laidOutWith == null) return null;
    // Between layouts the baseline measured last stands, as the size does.
    if (!_layingOut) return data._baseline;
    return data._baseline = child.getDistanceToBaseline(
      TextBaseline.alphabetic,
      onlyReal: true,
    );
  }

  // Layout.

  /// Width to lay out at when the parent sets no bound.
  static const double _unboundedWidth = 800;

  @override
  bool get isRepaintBoundary => true;

  /// The page's min-content width: its widest word, line of `pre` text,
  /// picture or inline widget, with the margins and padding around it.
  @override
  double computeMinIntrinsicWidth(double height) => _contentWidths().$1;

  /// The page's max-content width: its widest line unwrapped. A page with
  /// a block widget is as wide as it is given, as the widget fills its
  /// line, and the widget is never asked for its widths: it answers
  /// [fillingWidth], which a parent bounds.
  @override
  double computeMaxIntrinsicWidth(double height) {
    final (least, most) = _contentWidths();
    if (_fillsWidth) return math.max(least, fillingWidth);
    return most;
  }

  /// The max-content width of a page that holds a block widget: wider than
  /// any view, and finite, as intrinsic widths must be.
  static const double fillingWidth = 100000;

  /// The page's min-content and max-content widths, kept until what it
  /// shows changes; `null` until measured.
  (double, double)? _widths;

  /// Whether the widths were read: from then on each layout of a change
  /// measures them first, so no box is laid out after a change without
  /// being measured, which would leave its widths from before taken as
  /// current.
  var _widthsWanted = false;

  /// Whether a block widget shows, which fills the width it is given.
  var _fillsWidth = false;

  /// The width of each inline widget at max-content, and -1 for a block
  /// one, when the widths were measured.
  Map<int, double> _slotsMeasured = const {};

  /// Whether the page is being measured: inline widgets answer with their
  /// max-content width, without being laid out.
  var _measuringWidths = false;

  /// How many times the page's widths were measured, for tests and
  /// profiling.
  int widthsMeasured = 0;

  (double, double) _contentWidths() {
    _widthsWanted = true;
    _collectSlots();
    final slots = {
      for (final MapEntry(key: node, value: child) in _slots.entries)
        node: switch (_dataOf(child).placement) {
          HtmlSlotPlacement.inline => child.getMaxIntrinsicWidth(
            double.infinity,
          ),
          HtmlSlotPlacement.block => -1.0,
        },
    };
    final known = _widths;
    if (known != null && _sameSlots(slots)) return known;
    widthsMeasured++;
    final wasLoaded = _source.isLoaded;
    final document = _source.document;
    final arena = document.arena;
    // The lines an inline widget stands on are measured again when it
    // changed width, or was measured last at the width it was laid out at.
    for (final MapEntry(key: node, value: width) in slots.entries) {
      final kept = _slotsMeasured[node] == width;
      if (kept || width < 0 || node >= arena.length) continue;
      arena.markDirty(node, DirtyFlags.layout);
    }
    _measuringWidths = true;
    final (double, double) widths;
    try {
      widths = document.contentWidths();
    } finally {
      _measuringWidths = false;
    }
    _fillsWidth = _showsBlockSlot(document);
    _slotsMeasured = slots;
    _widths = widths;
    // A page let go of at rest and made again to be measured is let go of
    // again, unless a layout that needs it is due.
    final idle = _laidOut && !_layingOut && !_contentChanged;
    if (!wasLoaded && idle) _source.release();
    return widths;
  }

  bool _sameSlots(Map<int, double> slots) {
    if (slots.length != _slotsMeasured.length) return false;
    for (final MapEntry(key: node, value: width) in slots.entries) {
      if (_slotsMeasured[node] != width) return false;
    }
    return true;
  }

  bool _showsBlockSlot(FluffyDocument document) {
    for (final MapEntry(key: node, value: child) in _slots.entries) {
      if (_dataOf(child).placement != HtmlSlotPlacement.block) continue;
      if (node < document.arena.length && _isShownIn(document, node)) {
        return true;
      }
    }
    return false;
  }

  /// The size of an inline widget for [_contentWidths]: as wide as it
  /// wants, as tall as it was laid out at that width.
  ReplacedBox _slotAtMaxContent(RenderBox child, HtmlSlotParentData data) {
    final width = child.getMaxIntrinsicWidth(double.infinity);
    final height = switch (data._laidOutSize) {
      Size(width: final laid, :final height) when laid == width => height,
      _ => child.getMinIntrinsicHeight(width),
    };
    return (width: width, height: height, ratio: false);
  }

  void _collectSlots() {
    _slots.clear();
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.node >= 0) _slots[data.node] = child;
      child = data.nextSibling;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _widthFor(constraints);
    if (width == _width && hasSize) return constraints.constrain(size);
    return constraints.constrain(Size(width, 0));
  }

  /// The width the page is laid out at: the width it is given, or with
  /// [fitContent] the width CSS gives a box of `width: fit-content`.
  double _widthFor(BoxConstraints constraints) {
    final bounded = constraints.hasBoundedWidth;
    if (!_fitContent) {
      return switch (bounded) {
        true => constraints.maxWidth,
        false => _unboundedWidth,
      };
    }
    final (least, most) = _contentWidths();
    final available = switch ((bounded, _fillsWidth)) {
      (true, _) => constraints.maxWidth,
      (false, true) => _unboundedWidth,
      (false, false) => most,
    };
    final fit = switch (_fillsWidth) {
      true => math.max(least, available),
      false => math.min(most, math.max(least, available)),
    };
    return constraints.constrainWidth(fit);
  }

  var _fitContent = false;

  /// Whether the page is laid out as wide as its content rather than as
  /// wide as it is given, as CSS sizes a box of `width: fit-content`: its
  /// max-content width, up to the width it is given, and no less than its
  /// min-content width; with no bound, its max-content width. A page with
  /// a block widget fills the width it is given. One layout does it, from
  /// the widths the intrinsic sizes read.
  bool get fitContent => _fitContent;

  set fitContent(bool value) {
    if (value == _fitContent) return;
    _fitContent = value;
    markNeedsLayout();
  }

  /// Whether the page was laid out, and nothing it shows changed since.
  var _laidOut = false;
  var _contentChanged = true;
  var _laidOutSize = Size.zero;

  @override
  void performLayout() {
    if (!_laidOut && _takeRest()) return;
    if (_widthsWanted) _contentWidths();
    _collectSlots();
    final width = _widthFor(constraints);
    final widthChanged = width != _width;
    _width = width;
    final changed = [
      for (final MapEntry(key: node, value: child) in _slots.entries)
        if (_resized(child, _dataOf(child), widthChanged: widthChanged)) node,
    ];
    final same =
        _laidOut && !widthChanged && !_contentChanged && changed.isEmpty;
    if (same) {
      size = constraints.constrain(_laidOutSize);
      _scheduleRelease();
      return;
    }
    final document = this.document;
    for (final node in changed) {
      if (node < document.arena.length) {
        document.arena.markDirty(node, DirtyFlags.layout);
      }
    }
    _layingOut = true;
    try {
      document.pump(width, _viewportHeight);
    } finally {
      _layingOut = false;
    }
    _placeSlots();
    _noteRestingSlots();
    final keptBefore = [
      switch (widthChanged) {
        true => 0,
        false => _keptBefore,
      },
      ...changed,
    ].reduce(math.min);
    _keptBefore = _allKept;
    final inPlace =
        !widthChanged &&
        changed.isEmpty &&
        _notePatchedStretch(_laidOutSize.height);
    if (!inPlace) _noteStableTop(keptBefore, changed);
    _laidOutSize = Size(width, contentHeight);
    size = constraints.constrain(_laidOutSize);
    _shownText = null;
    _laidOut = true;
    _contentChanged = false;
    _pictureStale = true;
    _highlightBoxes = null;
    _highlightMeasured = false;
    if (_highlight != null) _measureHighlight();
    markNeedsPaint();
    _signalLayout();
    _readText(keptBefore: keptBefore);
    _semantics.stale = true;
    markNeedsSemanticsUpdate();
    // A small page of text alone is drawn and let go of at once, so a frame
    // that lays out many, as a chat does as it opens, holds one document at
    // a time. One with widgets keeps it while they settle, as highlighted
    // code and diagrams change their size once they are ready.
    _cancelRelease();
    if (!_source.releasable || _editable) return;
    // A page being streamed into keeps its document between updates, so
    // each parses and lays out only what changed.
    if (_slots.isNotEmpty || _source.streaming) {
      _scheduleRelease();
      return;
    }
    _record();
    _releaseDocument();
  }

  /// Whether [child] needs its element laid out again: a widget whose size
  /// changed since layout last measured it, one not measured yet, or an
  /// inline one after the page changed width, which is as wide as it may
  /// grow.
  bool _resized(
    RenderBox child,
    HtmlSlotParentData data, {
    required bool widthChanged,
  }) {
    final inline = data.placement == HtmlSlotPlacement.inline;
    final constraints = data._laidOutWith;
    if (constraints == null) return true;
    if (inline && widthChanged) return true;
    final before = data._laidOutSize;
    _layingOut = true;
    try {
      _layOutSlot(child, constraints);
    } finally {
      _layingOut = false;
    }
    return child.size != before;
  }

  /// The height of the page's content: the root element's box, which holds
  /// the margins of what is in it.
  double get contentHeight {
    final engine = document.layout;
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return 0;
    final box = engine.borderBoxInDocument(root);
    return box.bottom.clamp(0, double.infinity);
  }

  void _placeSlots() {
    final document = this.document;
    final engine = document.layout;
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      final shown = data._laidOutWith != null && _isShown(data.node);
      data.shown = shown;
      // A widget the page does not show is laid out all the same, for
      // what reads its size, such as a selection sorting its text.
      if (data._laidOutWith == null) {
        _layingOut = true;
        try {
          _layOutSlot(child, switch (data.placement) {
            HtmlSlotPlacement.block => BoxConstraints.tightFor(width: _width),
            HtmlSlotPlacement.inline => BoxConstraints(maxWidth: _width),
          });
        } finally {
          _layingOut = false;
        }
      }
      if (shown) {
        final style = document.styles.styleOf(data.node);
        final metrics = BoxMetrics(style, _width, engine.units);
        final box = engine.borderBoxInDocument(data.node);
        _keepInBox(child, data, box.width - metrics.extraWidth);
        data.offset = Offset(
          box.left + metrics.contentLeft,
          box.top + metrics.contentTop,
        );
      }
      child = data.nextSibling;
    }
  }

  /// Lays an inline widget out at the [width] its box ended up with, where
  /// the last width tried for it was another one, as the columns of a table
  /// are sized.
  void _keepInBox(RenderBox child, HtmlSlotParentData data, double width) {
    if (data.placement != HtmlSlotPlacement.inline || width < 0) return;
    if (document.layout.standsUpright(data.node)) return;
    final constraints = _inlineConstraints(data, width);
    if (constraints == data._laidOutWith) return;
    final laidOut = data._laidOutSize?.width ?? 0;
    if ((laidOut - width).abs() < _sameWidth) return;
    final baseline = data._baseline;
    _layingOut = true;
    try {
      _layOutSlot(child, constraints);
    } finally {
      _layingOut = false;
    }
    data._baseline = baseline;
  }

  bool _isShown(int node) => _isShownIn(document, node);

  static bool _isShownIn(FluffyDocument document, int node) {
    final arena = document.arena;
    var cursor = node;
    var below = DocumentArena.noNode;
    while (cursor > 0 && arena.isElement(cursor)) {
      if (document.styles.styleOf(cursor).isDisplayNone) return false;
      final closedDetails =
          arena.atoms.resolve(arena.tagAtom[cursor]) == 'details' &&
          !arena.hasAttribute(cursor, arena.atoms.intern('open')) &&
          below != DocumentArena.noNode &&
          arena.atoms.resolve(arena.tagAtom[below]) != 'summary';
      if (closedDetails) return false;
      below = cursor;
      cursor = arena.parentIdx[cursor];
    }
    return true;
  }

  // Painting.

  /// The page as last drawn, in bands [bandHeight] tall from its top, the
  /// last reaching on past the page's end: a change records again only the
  /// bands it reaches, so a reply streamed into the page records about as
  /// much at each update as it changed, and an edit of a word only the
  /// bands of its paragraph.
  final List<PictureBand> _bands = [];

  /// How far down the page nothing drawn changed since the page was last
  /// recorded; with [_dirtyBottom], the stretch to record again.
  var _stableTop = 0.0;

  /// Where what changed since the page was last recorded ends, when it
  /// ends above the page's end.
  var _dirtyBottom = double.infinity;

  /// The first node the updates since the last layout made again
  /// ([DocumentSource.changedFrom]); [_allKept] when none did.
  var _keptBefore = _allKept;
  static const int _allKept = 1 << 30;

  /// How tall a band of the recording is.
  static const double bandHeight = 512;

  /// Bytes of the recording the view replays, for tests and profiling.
  int get recordedBytes => _bands.fold(
    0,
    (bytes, band) => bytes + band.picture.approximateBytesUsed,
  );

  /// Bands of the recording, for tests and profiling.
  int get bandCount => _bands.length;

  /// Bands recorded since the view was made, for tests and profiling.
  int bandsRecorded = 0;
  var _pictureStale = true;

  /// Lowers [_stableTop] to the top of what the layout just made may have
  /// changed: the last element the update kept before [keptBefore], whose
  /// style may follow from what comes after it, and the widgets that
  /// changed size.
  void _noteStableTop(int keptBefore, List<int> resized) {
    final engine = document.layout;
    var top = switch (keptBefore) {
      0 => 0.0,
      _allKept => double.infinity,
      _ => _topOfLastKept(keptBefore),
    };
    for (final node in resized) {
      if (node >= document.arena.length) continue;
      top = math.min(top, engine.borderBoxInDocument(node).top);
    }
    _stableTop = math.min(_stableTop, top);
    if (top.isFinite) _dirtyBottom = double.infinity;
  }

  /// The blocks whose text the updates since the last layout changed in
  /// place, with where they stood before; `null` once an update made nodes
  /// again, or before any.
  Map<int, Rect>? _patched;

  /// The blocks the last layout changed the text of in place, for reading
  /// the page's text again.
  Set<int>? _textChangedBlocks;
  var _onlyPatched = true;

  void _notePatch(List<int>? nodes) {
    if (nodes == null || !_laidOut || !_source.isLoaded) {
      _onlyPatched = false;
      _patched = null;
      return;
    }
    if (!_onlyPatched) return;
    final patched = _patched ??= {};
    final document = _source.document;
    final engine = document.layout;
    for (final node in nodes) {
      final block = _blockOfText(document, node);
      if (block == DocumentArena.noNode) {
        _onlyPatched = false;
        _patched = null;
        return;
      }
      patched.putIfAbsent(block, () => engine.borderBoxInDocument(block));
    }
  }

  /// The block whose lines hold the text node [node].
  static int _blockOfText(FluffyDocument document, int node) {
    final runs = document.layout.store.runs;
    for (
      var cursor = node;
      cursor != DocumentArena.noNode;
      cursor = document.arena.parentIdx[cursor]
    ) {
      if (runs.containsKey(cursor)) return cursor;
    }
    return DocumentArena.noNode;
  }

  /// Whether the blocks [_patched] holds stand where they stood with the
  /// page as tall as it was: what changed is then theirs alone, and the
  /// stretch they cover is all to record again.
  bool _notePatchedStretch(double heightBefore) {
    final patched = _patched;
    final onlyPatched = _onlyPatched;
    _patched = null;
    _onlyPatched = true;
    if (!onlyPatched || patched == null || patched.isEmpty) return false;
    if (contentHeight != heightBefore) return false;
    final engine = document.layout;
    Rect? stretch;
    for (final MapEntry(key: block, value: before) in patched.entries) {
      if (block >= document.arena.length) return false;
      final after = engine.borderBoxInDocument(block);
      if (after.top != before.top || after.height != before.height) {
        return false;
      }
      stretch = stretch?.expandToInclude(after) ?? after;
    }
    if (stretch == null) return false;
    _textChangedBlocks = patched.keys.toSet();
    // Ink reaches a little past a box: italics, underlines, outlines.
    _noteChangedBetween(stretch.top - 8, stretch.bottom + 8);
    return true;
  }

  /// Notes that what changed lies from [top] to [bottom] alone, nothing
  /// below it having moved.
  void _noteChangedBetween(double top, double bottom) {
    final clean = _stableTop == double.infinity;
    _stableTop = math.min(_stableTop, top);
    _dirtyBottom = switch (clean) {
      true => bottom,
      false => math.max(_dirtyBottom, bottom),
    };
  }

  double _topOfLastKept(int keptBefore) {
    final document = this.document;
    final arena = document.arena;
    final body = document.byTag('body');
    if (body == DocumentArena.noNode) return 0;
    var child = arena.lastChildIdx[body];
    while (child != DocumentArena.noNode &&
        (child >= keptBefore || !arena.isElement(child))) {
      child = arena.prevSiblingIdx[child];
    }
    if (child == DocumentArena.noNode) return 0;
    return document.layout.borderBoxInDocument(child).top;
  }

  void _dropBands() {
    for (final band in _bands) {
      band.picture.dispose();
    }
    _bands.clear();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_pictureStale || _bands.isEmpty) _record();
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    for (final band in _bands) {
      canvas.drawPicture(band.picture);
    }
    _paintSelection(canvas);
    _paintEdit(canvas);
    canvas.restore();
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.shown) context.paintChild(child, offset + data.offset);
      child = data.nextSibling;
    }
    _paintHighlight(context.canvas, offset);
    _paintHandles(context, offset);
    _scheduleRelease();
  }

  void _record() {
    final dirtyTop = _stableTop;
    final dirtyBottom = _dirtyBottom;
    _stableTop = double.infinity;
    _dirtyBottom = double.infinity;
    final count = math.max(1, (size.height / bandHeight).ceil());
    while (_bands.length > count) {
      _bands.removeLast().picture.dispose();
    }
    // A page let go of at rest needs its paragraphs' text recorded on its
    // own no more than it needs the paragraphs.
    _livePainter.recordsText = !_source.releasable || _editable;
    // The bands are recorded once from top to bottom, so paragraphs rebuilt
    // for them must not push out those they have yet to reach.
    document.layout.paragraphs.pass(
      () => _recordBands(count, dirtyTop, dirtyBottom),
    );
    _pictureStale = false;
    document.markPainted();
  }

  void _recordBands(int count, double dirtyTop, double dirtyBottom) {
    for (var index = 0; index < count; index++) {
      final top = index * bandHeight;
      final bottom = switch (index == count - 1) {
        true => double.infinity,
        false => top + bandHeight,
      };
      final kept = switch (index < _bands.length) {
        true => _bands[index],
        false => null,
      };
      final reached = bottom > dirtyTop && top < dirtyBottom;
      if (kept != null && kept.bottom == bottom && !reached) continue;
      bandsRecorded++;
      final band = (
        top: top,
        bottom: bottom,
        picture: _recordBand(top, bottom),
      );
      if (kept == null) {
        _bands.add(band);
        continue;
      }
      kept.picture.dispose();
      _bands[index] = band;
    }
  }

  /// Records what the page draws from [top] to [bottom], clipped to it:
  /// bands drawn one over the other make the picture of the whole page,
  /// which reaches past its sides and its ends as it did in one piece.
  ui.Picture _recordBand(double top, double bottom) {
    const far = 1e9;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..clipRect(
        Rect.fromLTRB(
          -far,
          switch (top) {
            0 => -far,
            _ => top,
          },
          far,
          math.min(bottom, far),
        ),
        doAntiAlias: false,
      );
    final visible = Rect.fromLTRB(
      0,
      top,
      size.width,
      math.max(top, math.min(bottom, size.height)),
    );
    _livePainter.paint(canvas, visible, scrollY: 0);
    return recorder.endRecording();
  }

  // The highlight.

  DocumentHighlight? _highlight;
  final BoxModelOverlay _highlightOverlay = BoxModelOverlay();

  /// The highlight's boxes, measured once per layout while the document is
  /// at hand, so drawing it never makes a page let go of again.
  BoxModelBoxes? _highlightBoxes;
  var _highlightMeasured = false;

  HighlightStyle _highlightStyle = const HighlightStyle.boxModel();

  /// How the highlight is drawn.
  HighlightStyle get highlightStyle => _highlightStyle;

  set highlightStyle(HighlightStyle value) {
    if (value == _highlightStyle) return;
    _highlightStyle = value;
    markNeedsPaint();
  }

  /// The element outlined over the page, as an inspector outlines it.
  DocumentHighlight? get highlight => _highlight;

  set highlight(DocumentHighlight? value) {
    if (value == _highlight) return;
    _highlight = value;
    _highlightBoxes = null;
    _highlightMeasured = false;
    markNeedsPaint();
  }

  /// The border box of the outlined element in this box's coordinates, or
  /// `null` when nothing is outlined.
  Rect? get highlightRect {
    if (!_laidOut) return null;
    _measureHighlight();
    return _highlightBoxes?.border;
  }

  /// The border box of the element [node] in this box's coordinates, or
  /// `null` before the first layout and when [node] is no element or is not
  /// rendered: where a host finds a block, as to keep its source in step.
  Rect? rectOf(int node) {
    final document = _laidOutDocument();
    if (document == null) return null;
    final isElement =
        node >= 0 &&
        node < document.arena.length &&
        document.arena.isElement(node);
    if (!isElement) return null;
    if (document.layout.style(node).isDisplayNone) return null;
    return document.layout.borderBoxInDocument(node);
  }

  /// Scrolls what holds this box until the outlined element shows, when it
  /// does not already; the element's margin and label are shown with it
  /// when they fit.
  void revealHighlight() {
    if (!attached || !_laidOut) return;
    _measureHighlight();
    final boxes = _highlightBoxes;
    if (boxes == null) return;
    final shown = switch (_highlightStyle) {
      BoxModelHighlightStyle() => boxes.margin.expandToInclude(boxes.border),
      LineIndicatorHighlightStyle() => boxes.border,
    };
    showOnScreen(rect: shown);
  }

  void _measureHighlight() {
    if (_highlightMeasured) return;
    _highlightMeasured = true;
    final highlight = _highlight;
    if (highlight == null) {
      _highlightBoxes = null;
      return;
    }
    final document = _laidOutDocument();
    if (document == null) {
      _highlightMeasured = false;
      return;
    }
    final node = highlight.nodeIn(document, _source.builder);
    _highlightBoxes = _highlightOverlay.measure(document, node);
  }

  void _paintHighlight(Canvas canvas, Offset offset) {
    if (_highlight == null) return;
    _measureHighlight();
    final boxes = _highlightBoxes;
    if (boxes == null) return;
    canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    switch (_highlightStyle) {
      case BoxModelHighlightStyle():
        _highlightOverlay.paintBoxes(canvas, boxes, Offset.zero & size);
      case final LineIndicatorHighlightStyle indicator:
        indicator.paint(canvas, boxes.border, size.width);
    }
    canvas.restore();
  }

  // Editing.

  var _editable = false;

  /// Whether the page is edited where it is shown: it keeps its document
  /// and its text between uses, which a caret maps through.
  bool get editable => _editable;

  set editable(bool value) {
    if (value == _editable) return;
    _editable = value;
    if (value) {
      _cancelRelease();
      if (_laidOut) _readText(force: true);
    }
    markNeedsPaint();
  }

  EditPaint? _editPaint;

  /// The caret, selection and composing text drawn over the page.
  EditPaint? get editPaint => _editPaint;

  set editPaint(EditPaint? value) {
    if (value == _editPaint) return;
    _editPaint = value;
    markNeedsPaint();
  }

  /// The element whose widget is at [point], in this box's frame, and
  /// whether it stands on a line, or `null` over none.
  ({int node, bool inline})? slotAt(Offset point) {
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.shown && (data.offset & child.size).contains(point)) {
        return (
          node: data.node,
          inline: data.placement == HtmlSlotPlacement.inline,
        );
      }
      child = data.nextSibling;
    }
    return null;
  }

  final Paint _editSelectionPaint = Paint();
  final Paint _caretPaint = Paint();

  /// The page's text read in offsets of the text it is built from, when
  /// the builder of the page can be edited and the page is laid out.
  EditGeometry? get editGeometry {
    if (!_laidOut || !attached) return null;
    final document = _laidOutDocument();
    if (document == null) return null;
    if (_source.builder case final EditableSource editable) {
      if (_text.runs.isEmpty) _readText(force: true);
      final slots = <int>[];
      final rects = <Rect?>[];
      for (final MapEntry(key: node, value: child) in _slots.entries) {
        final data = _dataOf(child);
        if (!data.shown || data.placement != HtmlSlotPlacement.block) continue;
        slots.add(node);
        rects.add(data.offset & child.size);
      }
      return EditGeometry(
        document: document,
        text: _text,
        source: editable,
        paragraphOf: paragraphOf,
        blockSlotRects: _blockRects,
        blockSlots: slots,
        blockSlotBoxes: rects,
      );
    }
    return null;
  }

  /// The text the page's builder last built, when it can be edited.
  String? get editableText => switch (_source.builder) {
    final EditableSource editable => editable.text,
    _ => null,
  };

  void _paintEdit(Canvas canvas) {
    final paint = _editPaint;
    if (paint == null) return;
    final shown = editableText;
    if (shown == null) return;
    if (!identical(shown, paint.text) && shown != paint.text) return;
    final geometry = editGeometry;
    if (geometry == null) return;
    if (!paint.collapsed) {
      _editSelectionPaint.color = paint.selectionColor;
      for (final rect in geometry.selectionRects(paint.base, paint.extent)) {
        canvas.drawRect(rect, _editSelectionPaint);
      }
    }
    if (paint.composing case (final start, final end)) {
      _caretPaint.color = paint.caretColor;
      for (final rect in geometry.selectionRects(start, end)) {
        canvas.drawRect(
          Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
          _caretPaint,
        );
      }
    }
    if (!paint.collapsed || !paint.showsCaret) return;
    final caret = geometry.caretRect(paint.extent);
    if (caret == null) return;
    _caretPaint.color = paint.caretColor;
    canvas.drawRect(
      Rect.fromLTWH(caret.left, caret.top, 2, caret.height),
      _caretPaint,
    );
  }

  // Letting the document go at rest.

  Timer? _release;

  /// What a page let go of still answers: the text it reads out and where
  /// its links are.
  String? _shownTextAtRest;
  List<(Rect, String)> _linksAtRest = const [];
  List<DocumentTable> _tablesAtRest = const [];

  /// How long a page with widgets keeps its document after it last laid
  /// out.
  static const Duration settleTime = Duration(seconds: 1);

  void _scheduleRelease() {
    if (_editable) return;
    if (!_source.isLoaded || _release != null) return;
    final wait = switch (_slots.isEmpty &&
        !_source.streaming &&
        _source.releasable) {
      true => Duration.zero,
      false => settleTime,
    };
    _release = Timer(wait, _releaseDocument);
  }

  void _cancelRelease() {
    _release?.cancel();
    _release = null;
  }

  void _releaseDocument() {
    _release = null;
    if (!attached) return;
    _letDocumentGo();
  }

  /// Lets the document go once the page is laid out and drawn as it is,
  /// keeping what the page answers without it.
  void _letDocumentGo() {
    if (!_source.isLoaded || _contentChanged) return;
    if (_pictureStale || !_laidOut) return;
    final selecting = _pieces.any((piece) => piece?.range != null);
    if (selecting) return;
    final document = _source.document;
    if (!_source.releasable) {
      // A page too long to make again keeps its document, but not the
      // paragraphs its picture was drawn from: tens of kilobytes of native
      // memory each, up to the pool's bound for every such view, made again
      // only if the page is read or drawn anew.
      document.layout.paragraphs.clear();
      return;
    }
    _shownTextAtRest = shownText;
    final readsOut = owner?.semanticsOwner != null;
    if (readsOut && _semantics.stale) _semantics.outline = _readOutline();
    _linksAtRest = _readLinks(document);
    _tablesAtRest = DocumentTables.read(document);
    for (final piece in _pieces) {
      piece?.rest();
    }
    _text = DocumentText.empty();
    _dropPainter();
    _source.release();
  }

  // Handing the page at rest to the next view of it.

  /// Where the widgets stood after the last layout, for [_handOverRest].
  Map<int, RestingSlot> _restingSlots = const {};

  void _noteRestingSlots() {
    _restingSlots = {
      for (final MapEntry(key: node, value: child) in _slots.entries)
        if (_dataOf(child) case HtmlSlotParentData(
          _laidOutWith: final constraints?,
          _laidOutSize: final size?,
        ))
          node: (
            placement: _dataOf(child).placement,
            constraints: constraints,
            size: size,
            offset: _dataOf(child).offset,
            shown: _dataOf(child).shown,
            baseline: _dataOf(child)._baseline,
          ),
    };
  }

  /// Counts the platform's font changes, which lay every page out again.
  static int get _systemFontsEpoch {
    if (!_watchingSystemFonts) {
      _watchingSystemFonts = true;
      PaintingBinding.instance.systemFonts.addListener(() => _fontsEpoch++);
    }
    return _fontsEpoch;
  }

  static var _fontsEpoch = 0;
  static var _watchingSystemFonts = false;

  /// Gives the source what the view shows as the view goes, the page laid
  /// out and drawn as it is: the next view of it at the same width draws
  /// it as it was, without making the document again.
  void _handOverRest() {
    final handsOver =
        _source.keepsRest &&
        _source.releasable &&
        !_editable &&
        _laidOut &&
        !_pictureStale &&
        !_contentChanged &&
        _bands.isNotEmpty &&
        _slots.length == _restingSlots.length;
    if (!handsOver) return;
    _letDocumentGo();
    if (_source.isLoaded) return;
    final pieces = switch (_registrar) {
      null => null,
      _ => [for (final piece in _pieces) piece?.atRest],
    };
    _source.keepRest(
      DocumentRest(
        width: _width,
        viewportHeight: _viewportHeight,
        size: _laidOutSize,
        fontsVersion: _source.fonts.version,
        systemFontsEpoch: _systemFontsEpoch,
        bands: List.of(_bands),
        shownText: _shownTextAtRest,
        links: _linksAtRest,
        tables: _tablesAtRest,
        outline: switch (_semantics.stale) {
          true => null,
          false => _semantics.outline,
        },
        pieces: pieces,
        slotNodes: _slotNodes,
        blockRects: _blockRects,
        slots: _restingSlots,
        widths: switch (_widths) {
          final widths? => (
            widths: widths,
            fillsWidth: _fillsWidth,
            measured: _slotsMeasured,
          ),
          null => null,
        },
      ),
    );
    _bands.clear();
  }

  /// Takes what the last view of the page kept at rest when it fits this
  /// view: the same width, viewport height and fonts, and widgets of the
  /// same sizes. The page then shows as it was, nothing made or laid out.
  bool _takeRest() {
    final rest = _source.rest;
    if (rest == null || _editable || _highlight != null) return false;
    final fits =
        rest.fontsVersion == _source.fonts.version &&
        rest.systemFontsEpoch == _systemFontsEpoch &&
        rest.viewportHeight == _viewportHeight &&
        (_registrar == null || rest.pieces != null);
    if (!fits) return false;
    _collectSlots();
    if (rest.widths case final kept?) {
      _widths ??= kept.widths;
      _fillsWidth = kept.fillsWidth;
      _slotsMeasured = kept.measured;
    }
    if (_widthFor(constraints) != rest.width) return false;
    if (_slots.length != rest.slots.length) return false;
    for (final MapEntry(key: node, value: child) in _slots.entries) {
      final kept = rest.slots[node];
      if (kept == null || kept.placement != _dataOf(child).placement) {
        return false;
      }
      child.layout(kept.constraints, parentUsesSize: true);
      if (child.size != kept.size) return false;
    }
    _source.takeRest();
    for (final MapEntry(key: node, value: child) in _slots.entries) {
      final kept = rest.slots[node];
      if (kept == null) continue;
      _dataOf(child)
        .._laidOutWith = kept.constraints
        .._laidOutSize = kept.size
        .._baseline = kept.baseline
        ..offset = kept.offset
        ..shown = kept.shown;
    }
    _restingSlots = rest.slots;
    _dropBands();
    _bands.addAll(rest.bands);
    _width = rest.width;
    _laidOutSize = rest.size;
    size = constraints.constrain(rest.size);
    _laidOut = true;
    _contentChanged = false;
    _pictureStale = false;
    _stableTop = double.infinity;
    _dirtyBottom = double.infinity;
    _keptBefore = _allKept;
    _shownText = null;
    _shownTextAtRest = rest.shownText;
    _linksAtRest = rest.links;
    _tablesAtRest = rest.tables;
    _text = DocumentText.empty();
    _slotNodes = rest.slotNodes;
    _blockRects = rest.blockRects;
    _adoptPieces(rest.pieces);
    if (rest.outline case final outline?) {
      _outlineSlots = _slots.keys.toList()..sort();
      _semantics
        ..outline = outline
        ..stale = false;
    }
    markNeedsPaint();
    _signalLayout();
    markNeedsSemanticsUpdate();
    return true;
  }

  void _adoptPieces(List<({List<Rect> boxes, bool hasContent})?>? kept) {
    final registrar = _registrar;
    if (registrar == null || kept == null) return;
    _dropPieces();
    for (var index = 0; index < kept.length; index++) {
      final atRest = kept[index];
      if (atRest == null) {
        _pieces.add(null);
        continue;
      }
      final piece = TextPiece(this, index)..restAs(atRest);
      _pieces.add(piece);
      registrar.add(piece);
    }
  }

  List<(Rect, String)> _readLinks(FluffyDocument document) {
    final arena = document.arena;
    final rects = ClientRects(document.layout);
    return [
      for (var node = 0; node < arena.length; node++)
        if (arena.isElement(node) && arena.tagAtom[node] == Atoms.a)
          if (arena.attribute(node, Atoms.hrefAttr) case final href?)
            for (final rect in rects.of(node)) (rect, href),
    ];
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final data = _dataOf(child);
    transform.translateByDouble(data.offset.dx, data.offset.dy, 0, 1);
  }

  // Hit testing, links and the cursor.

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.shown) {
        final hit = result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (result, transformed) =>
              child?.hitTest(result, position: transformed) ?? false,
        );
        if (hit) return true;
      }
      child = data.previousSibling;
    }
    return false;
  }

  Offset? _pointer;

  @override
  bool hitTestSelf(Offset position) {
    _pointer = position;
    return true;
  }

  /// The `href` of the link at [position], or `null`.
  String? linkAt(Offset position) {
    if (!hasSize) return null;
    if (!_source.isLoaded) {
      for (final (rect, href) in _linksAtRest) {
        if (rect.contains(position)) return href;
      }
      return null;
    }
    final document = this.document;
    final engine = document.layout;
    final arena = document.arena;
    var node = HitTester(engine).hitTest(position.dx, position.dy);
    while (node > 0) {
      if (arena.isElement(node) && arena.tagAtom[node] == Atoms.a) {
        if (arena.attribute(node, Atoms.hrefAttr) case final href?) {
          return href;
        }
      }
      node = arena.parentIdx[node];
    }
    return null;
  }

  /// The innermost table at [position], in this box's coordinates, or
  /// `null`. A page let go of at rest answers from the tables it recorded.
  DocumentTable? tableAt(Offset position) {
    if (!hasSize || !_laidOut) return null;
    if (!_source.isLoaded) {
      return DocumentTables.within(_tablesAtRest, position);
    }
    final laidOut = _laidOutDocument();
    if (laidOut == null) return null;
    return DocumentTables.at(laidOut, position);
  }

  /// The rows and cells of the table [node] of the document shown, or
  /// `null` when [node] is not a table of it.
  TableContent? tableContent(int node) {
    final wasLoaded = _source.isLoaded;
    final laidOut = _laidOutDocument();
    if (laidOut == null) return null;
    final content = TableContent.read(laidOut.arena, node);
    if (!wasLoaded) _scheduleRelease();
    return content;
  }

  /// Called after the frame in which the page was laid out again, so a
  /// control anchored to a table or another box can find where it moved to.
  VoidCallback? onLaidOut;
  var _layoutSignalPending = false;

  void _signalLayout() {
    if (_layoutSignalPending || onLaidOut == null) return;
    _layoutSignalPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _layoutSignalPending = false;
      if (attached) onLaidOut?.call();
    });
  }

  String? _pressedLink;

  /// Where a `<summary>` was pressed, to open or close its `<details>` once
  /// the press is a tap.
  Offset? _pressedSummaryAt;

  void _tapped() {
    final href = _pressedLink;
    final summaryAt = _pressedSummaryAt;
    _pressedLink = null;
    _pressedSummaryAt = null;
    if (href != null) {
      onLinkTap?.call(href);
      return;
    }
    if (summaryAt == null || !_togglesDetails) return;
    final wasLoaded = _source.isLoaded;
    final summary = _summaryAt(summaryAt);
    if (summary != null) _source.toggleDetails(summary);
    if (!wasLoaded) _scheduleRelease();
  }

  /// Whether a tap on a summary opens or closes its details: always on a
  /// page that is read, and with Control or Command held on one edited,
  /// where a click puts the caret in the summary, as a link opens.
  bool get _togglesDetails {
    if (!_editable) return true;
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  /// The `<summary>` at [position] that opens or closes its `<details>`,
  /// or `null`; a link inside a summary is the link's.
  int? _summaryAt(Offset position) {
    if (!hasSize || !_source.mayHaveDetails) return null;
    final document = _laidOutDocument();
    if (document == null) return null;
    final arena = document.arena;
    var node = HitTester(document.layout).hitTest(position.dx, position.dy);
    while (node > 0) {
      if (arena.isElement(node)) {
        final tag = arena.tagAtom[node];
        if (tag == Atoms.a) return null;
        if (tag == Atoms.summary) return node;
      }
      node = arena.parentIdx[node];
    }
    return null;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerScrollEvent) {
      _wheeled(event, entry.localPosition);
      return;
    }
    if (event is PointerPanZoomStartEvent) {
      _acrossNode = scrollerAcrossAt(entry.localPosition);
      if (_acrossNode != null) _across.addPointerPanZoom(event);
      return;
    }
    if (event is! PointerDownEvent) return;
    final href = switch (onLinkTap) {
      null => null,
      _ => linkAt(entry.localPosition),
    };
    if (href != null) {
      _pressedLink = href;
      _tap.addPointer(event);
      return;
    }
    if (!_source.mayHaveDetails) return;
    final wasLoaded = _source.isLoaded;
    final onSummary = _summaryAt(entry.localPosition) != null;
    if (!wasLoaded) _scheduleRelease();
    if (!onSummary) return;
    _pressedSummaryAt = entry.localPosition;
    _tap.addPointer(event);
  }

  /// A wheel turned across, or turned with Shift held, over a box that
  /// scrolls across takes the turn; any other goes to what holds the page.
  void _wheeled(PointerScrollEvent event, Offset position) {
    final delta = event.scrollDelta;
    final across = switch (delta.dx) {
      0 when HardwareKeyboard.instance.isShiftPressed => delta.dy,
      final dx => dx,
    };
    final isAcross = across != 0 && across.abs() >= delta.dy.abs();
    final isShifted = across != 0 && delta.dx == 0;
    if (!isAcross && !isShifted) return;
    final node = scrollerAcrossAt(position);
    if (node == null) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      scrollAcross(node, across);
    });
  }

  void _draggedAcross(DragUpdateDetails details) {
    final node = _acrossNode;
    if (node == null) return;
    scrollAcross(node, -details.delta.dx);
  }

  /// The innermost box at [position] that scrolls across, such as a table
  /// too wide for the page, or `null`.
  int? scrollerAcrossAt(Offset position) {
    final document = _laidOutDocument();
    if (document == null) return null;
    final engine = document.layout;
    final arena = document.arena;
    var node = HitTester(engine).hitTest(position.dx, position.dy);
    while (node != DocumentArena.noNode && arena.isElement(node)) {
      final tag = arena.tagAtom[node];
      if (tag == Atoms.html || tag == Atoms.body) return null;
      final overflow = engine.style(node).overflowX;
      final scrolls = overflow == Kw.auto || overflow == Kw.scroll;
      if (scrolls && engine.scrollRange(node).width > 0) return node;
      node = arena.flatParent(node);
    }
    return null;
  }

  /// Scrolls the box [node] across by [dx]: whether it moved. Its text and
  /// widgets are found where they now show.
  bool scrollAcross(int node, double dx) {
    final document = _laidOutDocument();
    if (document == null || node >= document.arena.length) return false;
    final engine = document.layout;
    final current = engine.scrollOf(node);
    if (!engine.setScroll(node, current.dx + dx, current.dy)) return false;
    _source.noteScroll(node, engine.scrollOf(node));
    // The bands the box crosses are drawn again; ink reaches a little past
    // it, as an outline does.
    final box = engine.borderBoxInDocument(node);
    _noteChangedBetween(box.top - 8, box.bottom + 8);
    _placeSlots();
    _readText(force: true);
    _pictureStale = true;
    _highlightBoxes = null;
    _highlightMeasured = false;
    markNeedsPaint();
    onLaidOut?.call();
    return true;
  }

  (Offset, String?)? _cursorAt;

  @override
  MouseCursor get cursor {
    final pointer = _pointer;
    if (pointer == null) return MouseCursor.defer;
    final href = switch (_cursorAt) {
      (final at, final link) when at == pointer => link,
      _ => linkAt(pointer),
    };
    _cursorAt = (pointer, href);
    if (href != null) return SystemMouseCursors.click;
    return MouseCursor.defer;
  }

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker => attached;

  // Semantics.

  /// The page's semantics nodes, kept between builds.
  late final DocumentSemantics _semantics = DocumentSemantics(
    reveal: (rect) => showOnScreen(rect: rect),
    onLink: () => onLinkTap,
  );

  /// The elements widgets stand in for, in the order [_semantics] numbers
  /// them.
  List<int> _outlineSlots = const [];

  /// The band of the page whose widgets have their own semantics built,
  /// around what shows: a widget outside it is read out as its element's
  /// text, so a scroll builds the semantics of the few widgets near what
  /// shows rather than of every widget on the page.
  Rect _semanticsWindow = Rect.largest;
  Rect? _nextSemanticsWindow;

  /// How far past what shows, in heights of what shows, the widgets have
  /// their own semantics built.
  static const double semanticsReach = 2;

  bool _inSemanticsWindow(Rect rect) =>
      rect.bottom >= _semanticsWindow.top &&
      rect.top <= _semanticsWindow.bottom;

  bool _slotBuilt(int slot) {
    if (slot >= _outlineSlots.length) return false;
    final child = _slots[_outlineSlots[slot]];
    if (child == null || !child.hasSize) return false;
    final data = _dataOf(child);
    return data.shown && _inSemanticsWindow(data.offset & child.size);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      final built =
          data.shown &&
          child.hasSize &&
          _inSemanticsWindow(data.offset & child.size);
      if (built) visitor(child);
      child = data.nextSibling;
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = textDirection;
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (_semantics.stale) _semantics.outline = _readOutline();
    _semantics.assemble(node, config, children, _slotBuilt, textDirection);
    _followShown(node.parentPaintClipRect);
  }

  DocumentOutline _readOutline() {
    final nodes = _slots.keys.toList()..sort();
    _outlineSlots = nodes;
    if (!hasSize) return DocumentOutline.empty;
    if (!_source.isLoaded) {
      return DocumentOutline.lines(
        _shownTextAtRest ?? '',
        Offset.zero & size,
      );
    }
    // An editable page's text is read at each layout with its empty lines.
    final readText = _editable && _text.runs.isNotEmpty;
    return DocumentOutline.read(
      document,
      nodes,
      [
        for (final node in nodes)
          switch (_slots[node]) {
            final child? when _dataOf(child).shown && child.hasSize =>
              _dataOf(child).offset & child.size,
            _ => null,
          },
      ],
      text: switch (readText) {
        true => _text,
        false => null,
      },
      prior: _semantics.outline,
    );
  }

  /// Moves the band whose widgets have their own semantics when [shown],
  /// the part of the page that shows, left it: at the next frame, as the
  /// nodes cannot change while they are being built.
  void _followShown(Rect? shown) {
    if (shown == null) {
      _moveSemanticsWindow(Rect.largest);
      return;
    }
    if (shown.isEmpty) return;
    final window = _nextSemanticsWindow ?? _semanticsWindow;
    final reach = semanticsReach * math.max(shown.height, 100);
    final holds = window.top <= shown.top && window.bottom >= shown.bottom;
    final wider = window.height > shown.height + 2 * reach + 1;
    if (holds && !wider) return;
    _moveSemanticsWindow(
      Rect.fromLTRB(
        Rect.largest.left,
        shown.top - reach,
        Rect.largest.right,
        shown.bottom + reach,
      ),
    );
  }

  void _moveSemanticsWindow(Rect window) {
    if (window == (_nextSemanticsWindow ?? _semanticsWindow)) return;
    final scheduled = _nextSemanticsWindow != null;
    _nextSemanticsWindow = window;
    if (scheduled) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final next = _nextSemanticsWindow;
      _nextSemanticsWindow = null;
      if (next == null || !attached) return;
      _semanticsWindow = next;
      markNeedsSemanticsUpdate();
    });
  }

  TextDirection _textDirection = TextDirection.ltr;

  /// The direction the text read out runs in.
  TextDirection get textDirection => _textDirection;

  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    _semantics.stale = true;
    markNeedsSemanticsUpdate();
  }

  /// The text the page shows, paragraphs on lines of their own, without
  /// what the widgets standing in for elements show.
  String get shownText {
    if (!hasSize) return '';
    if (!_source.isLoaded) {
      if (_shownTextAtRest case final text?) return text;
    }
    return _shownText ??= _readShownText(document);
  }

  /// The text [shownText] read since the page was last laid out.
  String? _shownText;

  String _readShownText(FluffyDocument document) {
    // In a selection area the layout read the page's text already.
    final readByLayout = _registrar != null && _text.runs.isNotEmpty;
    final text = switch (readByLayout) {
      true => _text,
      false => DocumentText.read(document, const []),
    };
    if (text.runs.isEmpty) return '';
    return text.textBetween(
      (run: 0, offset: 0),
      (run: text.runs.length - 1, offset: text.runs.last.length),
    );
  }

  // Selection.

  SelectionRegistrar? _registrar;

  SelectionRegistrar? get registrar => _registrar;

  /// Where the pieces of text register to be selected, `null` when the
  /// view is not in a selection area.
  set registrar(SelectionRegistrar? value) {
    if (identical(value, _registrar)) return;
    _dropPieces();
    _registrar = value;
    markNeedsLayout();
  }

  DocumentSelectionDelegate? _selectionDelegate;

  DocumentSelectionDelegate? get selectionDelegate => _selectionDelegate;

  set selectionDelegate(DocumentSelectionDelegate? value) {
    if (identical(value, _selectionDelegate)) return;
    if (identical(_selectionDelegate?.order, this)) {
      _selectionDelegate?.order = null;
    }
    _selectionDelegate = value?..order = this;
  }

  final Paint _selectionPaint = Paint();

  Color get selectionColor => _selectionPaint.color;

  set selectionColor(Color value) {
    if (_selectionPaint.color == value) return;
    _selectionPaint.color = value;
    markNeedsPaint();
  }

  /// The pieces of text between the widgets, by their place; `null` for a
  /// place with no text.
  final List<TextPiece?> _pieces = [];

  /// The elements widgets stand in for, in document order.
  List<int> _slotNodes = const [];

  DocumentText _text = DocumentText.empty();
  List<ui.Rect?> _blockRects = const [];

  @override
  DocumentText get text => _text;

  @override
  RenderBox get box => this;

  @override
  ui.Paragraph paragraphOf(InlineRun run) =>
      document.layout.inline.paragraphFor(run);

  /// Makes the page's text again after the document was let go of, for a
  /// selection event: the same markup lays out the same, the widgets at
  /// the sizes they had.
  @override
  void ensureText() {
    if (_source.isLoaded && _text.runs.isNotEmpty) return;
    if (_laidOutDocument() == null) return;
    _readText(force: true);
  }

  /// The document laid out as shown, made again if it was let go of, or
  /// `null` before the first layout.
  FluffyDocument? _laidOutDocument() {
    if (!_laidOut) return null;
    return document..pump(_width, _viewportHeight);
  }

  /// What the selection runs through in the document, or `null` when none
  /// of the page's text is selected.
  DocumentRange? get selectedRange {
    final document = _laidOutDocument();
    if (document == null) return null;
    ensureText();
    return readDocumentRange(
      document: document,
      text: _text,
      pieces: _pieces,
      slots: _slotNodes,
    );
  }

  /// Where [text] shows in the page, one rectangle per line of each match,
  /// in this object's frame, as a find bar marks it.
  List<FindMatch> find(String text) => switch (_laidOutDocument()) {
    final document? => TextFinder(document).find(text),
    null => const [],
  };

  @override
  bool get hasText => _source.isLoaded && _text.runs.isNotEmpty;

  @override
  List<ui.Rect?> get blockSlotRects => _blockRects;

  @override
  bool blockSlotBeside(int index, {required bool after}) {
    final slot = switch (after) {
      true => index,
      false => index - 1,
    };
    if (slot < 0 || slot >= _slotNodes.length) return false;
    return _blockRects[slot] != null;
  }

  @override
  void selectionChanged() {
    if (attached) markNeedsPaint();
  }

  @override
  int? orderOf(Selectable selectable) {
    if (selectable is TextPiece && identical(selectable.host, this)) {
      return selectable.index * 2;
    }
    final boxes = selectable.boundingBoxes;
    if (boxes.isEmpty || !attached) return null;
    final transform = selectable.getTransformTo(this);
    final center = MatrixUtils.transformRect(transform, boxes.first).center;
    for (var slot = 0; slot < _slotNodes.length; slot++) {
      final child = _slots[_slotNodes[slot]];
      if (child == null || !child.hasSize) continue;
      final data = _dataOf(child);
      if (!data.shown) continue;
      if ((data.offset & child.size).contains(center)) return slot * 2 + 1;
    }
    return null;
  }

  /// Reads the text of the layout just made and gives each piece of it
  /// between widgets a [TextPiece] in the selection area.
  ///
  /// The text of the blocks before [keptBefore], the first node changed
  /// since the last read, is taken over, and the pieces wholly in it keep
  /// what they worked out.
  void _readText({bool force = false, int keptBefore = 0}) {
    final registrar = _registrar;
    if (registrar == null && !force && !_editable) return;
    final nodes = _slots.keys.toList()..sort();
    _slotNodes = nodes;
    final prior = _text;
    final changedBlocks = _textChangedBlocks;
    _textChangedBlocks = null;
    _text = DocumentText.read(
      document,
      nodes,
      prior: prior,
      keptBefore: keptBefore,
      changedBlocks: changedBlocks,
      emptyLines: _editable,
    );
    if (registrar == null) return;
    final firstChanged = _text.firstChangedRun(prior);
    final keptSlots = nodes.where((node) => node < keptBefore).length;
    _blockRects = [
      for (final node in nodes)
        switch (_slots[node]) {
          final child?
              when _dataOf(child).shown &&
                  _dataOf(child).placement == HtmlSlotPlacement.block =>
            _dataOf(child).offset & child.size,
          _ => null,
        },
    ];
    final count = _text.pieces.length;
    while (_pieces.length > count) {
      _drop(_pieces.removeLast());
    }
    for (var index = 0; index < count; index++) {
      final hasText = _text.pieces[index].isNotEmpty;
      final existing = switch (index < _pieces.length) {
        true => _pieces[index],
        false => null,
      };
      if (!hasText) {
        _drop(existing);
        _setPiece(index, null);
        continue;
      }
      if (existing != null) {
        final runs = _text.pieces[index];
        final same = index < keptSlots && runs.last.run < firstChanged;
        if (!same) existing.layoutChanged();
        continue;
      }
      final piece = TextPiece(this, index);
      _setPiece(index, piece);
      registrar.add(piece);
    }
  }

  void _setPiece(int index, TextPiece? piece) {
    if (index < _pieces.length) {
      _pieces[index] = piece;
      return;
    }
    _pieces.add(piece);
  }

  void _drop(TextPiece? piece) {
    if (piece == null) return;
    _registrar?.remove(piece);
    piece.dispose();
  }

  void _dropPieces() {
    for (final piece in _pieces) {
      _drop(piece);
    }
    _pieces.clear();
  }

  /// The page's text changed: what was selected in it is gone.
  void _resetSelection() {
    for (final piece in _pieces) {
      piece?.reset();
    }
  }

  void _paintSelection(Canvas canvas) {
    for (final piece in _pieces) {
      if (piece == null || piece.range == null) continue;
      for (final rect in piece.selectionRects()) {
        canvas.drawRect(rect, _selectionPaint);
      }
    }
  }

  void _paintHandles(PaintingContext context, Offset offset) {
    for (final piece in _pieces) {
      if (piece == null) continue;
      final (startLink, endLink) = piece.handles;
      if (startLink == null && endLink == null) continue;
      final geometry = piece.value;
      if ((startLink, geometry.startSelectionPoint) case (
        final link?,
        final point?,
      )) {
        context.pushLayer(
          LeaderLayer(link: link, offset: offset + point.localPosition),
          (context, offset) {},
          Offset.zero,
        );
      }
      if ((endLink, geometry.endSelectionPoint) case (
        final link?,
        final point?,
      )) {
        context.pushLayer(
          LeaderLayer(link: link, offset: offset + point.localPosition),
          (context, offset) {},
          Offset.zero,
        );
      }
    }
  }
}
