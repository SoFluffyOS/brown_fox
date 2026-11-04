import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_selection_delegate.dart';
import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:fluffy_render/src/document_view/slot_sizes.dart';
import 'package:fluffy_render/src/document_view/text_piece.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/paint/paint.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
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
}

/// A [FluffyDocument] laid out as tall as it is, as text is: the page at
/// the width it is given, with host widgets in place of the elements they
/// stand for, links that call back, and the text cursor over text.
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
    required FluffyDocument document,
    required SlotSizes slotSizes,
    this.onLinkTap,
    double viewportHeight = 600,
    SelectionRegistrar? registrar,
    DocumentSelectionDelegate? selectionDelegate,
    Color selectionColor = const Color(0x663390FF),
  }) : _document = document,
       _slotSizes = slotSizes,
       _viewportHeight = viewportHeight,
       _registrar = registrar,
       _selectionDelegate = selectionDelegate,
       _painter = HtmlPainter(document, showScrollbars: false) {
    slotSizes.layouter = this;
    selectionDelegate?.order = this;
    _selectionPaint.color = selectionColor;
    _tap = TapGestureRecognizer(debugOwner: this)..onTap = _tapped;
  }

  FluffyDocument _document;
  SlotSizes _slotSizes;
  HtmlPainter _painter;
  late final TapGestureRecognizer _tap;

  FluffyDocument get document => _document;

  set document(FluffyDocument value) {
    if (identical(value, _document)) return;
    if (attached) _unlisten();
    _document = value;
    _painter.dispose();
    _painter = HtmlPainter(value, showScrollbars: false);
    if (attached) _listen();
    _resetSelection();
    markNeedsLayout();
  }

  SlotSizes get slotSizes => _slotSizes;

  set slotSizes(SlotSizes value) {
    if (identical(value, _slotSizes)) return;
    if (identical(_slotSizes.layouter, this)) _slotSizes.layouter = null;
    _slotSizes = value..layouter = this;
    markNeedsLayout();
  }

  /// Called with the `href` of a link that was tapped.
  void Function(String href)? onLinkTap;

  /// The height `vh` units and percentages of the page measure against.
  double _viewportHeight;

  double get viewportHeight => _viewportHeight;

  set viewportHeight(double value) {
    if (value == _viewportHeight) return;
    _viewportHeight = value;
    markNeedsLayout();
  }

  void _listen() {
    _document.addListener(markNeedsLayout);
    _document.repaints.addListener(markNeedsPaint);
  }

  void _unlisten() {
    _document.removeListener(markNeedsLayout);
    _document.repaints.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _unlisten();
    super.detach();
  }

  @override
  void dispose() {
    _dropPieces();
    if (identical(_selectionDelegate?.order, this)) {
      _selectionDelegate?.order = null;
    }
    _tap.dispose();
    _painter.dispose();
    if (identical(_slotSizes.layouter, this)) _slotSizes.layouter = null;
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
      .._laidOutSize = child.size;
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
    final size = _layOutSlot(child, BoxConstraints(maxWidth: _width));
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
    if (_dataOf(child).placement != HtmlSlotPlacement.block) return null;
    return _layOutSlot(child, BoxConstraints.tightFor(width: width)).height;
  }

  @override
  double? slotBaseline(int node) {
    final child = _slotOf(node);
    if (child == null || !_layingOut) return null;
    if (_dataOf(child).placement != HtmlSlotPlacement.inline) return null;
    if (_dataOf(child)._laidOutWith == null) return null;
    return child.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true);
  }

  // Layout.

  /// Width to lay out at when the parent sets no bound.
  static const double _unboundedWidth = 800;

  @override
  bool get isRepaintBoundary => true;

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => _unboundedWidth;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = _widthFor(constraints);
    if (width == _width && hasSize) return constraints.constrain(size);
    return constraints.constrain(Size(width, 0));
  }

  double _widthFor(BoxConstraints constraints) =>
      switch (constraints.hasBoundedWidth) {
        true => constraints.maxWidth,
        false => _unboundedWidth,
      };

  @override
  void performLayout() {
    final width = _widthFor(constraints);
    final widthChanged = width != _width;
    _width = width;
    final arena = _document.arena;
    _slots.clear();
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.node >= 0 && data.node < arena.length) {
        _slots[data.node] = child;
        _noteResize(child, data, widthChanged: widthChanged);
      }
      child = data.nextSibling;
    }
    _layingOut = true;
    try {
      _document.pump(width, _viewportHeight);
    } finally {
      _layingOut = false;
    }
    _placeSlots();
    size = constraints.constrain(Size(width, contentHeight));
    _readText();
  }

  /// A widget whose size changed since layout last measured it makes its
  /// element's box lay out again; so does an inline one after the page
  /// changed width, which is as wide as it may grow.
  void _noteResize(
    RenderBox child,
    HtmlSlotParentData data, {
    required bool widthChanged,
  }) {
    final arena = _document.arena;
    final inline = data.placement == HtmlSlotPlacement.inline;
    final constraints = data._laidOutWith;
    if (constraints == null) {
      arena.markDirty(data.node, DirtyFlags.layout);
      return;
    }
    if (inline && widthChanged) {
      arena.markDirty(data.node, DirtyFlags.layout);
      return;
    }
    final before = data._laidOutSize;
    _layingOut = true;
    try {
      _layOutSlot(child, constraints);
    } finally {
      _layingOut = false;
    }
    if (child.size != before) arena.markDirty(data.node, DirtyFlags.layout);
  }

  /// The height of the page's content: the root element's box, which holds
  /// the margins of what is in it.
  double get contentHeight {
    final engine = _document.layout;
    final root = engine.rootElement();
    if (root == DocumentArena.noNode) return 0;
    final box = engine.borderBoxInDocument(root);
    return box.bottom.clamp(0, double.infinity);
  }

  void _placeSlots() {
    final engine = _document.layout;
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
        final style = _document.styles.styleOf(data.node);
        final metrics = BoxMetrics(style, _width);
        final box = engine.borderBoxInDocument(data.node);
        data.offset = Offset(
          box.left + metrics.contentLeft,
          box.top + metrics.contentTop,
        );
      }
      child = data.nextSibling;
    }
  }

  bool _isShown(int node) {
    final arena = _document.arena;
    var cursor = node;
    var below = DocumentArena.noNode;
    while (cursor > 0 && arena.isElement(cursor)) {
      if (_document.styles.styleOf(cursor).isDisplayNone) return false;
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

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    _painter.paint(canvas, Offset.zero & size);
    _paintSelection(canvas);
    canvas.restore();
    _document.markPainted();
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.shown) context.paintChild(child, offset + data.offset);
      child = data.nextSibling;
    }
    _paintHandles(context, offset);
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
    final engine = _document.layout;
    final arena = _document.arena;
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

  String? _pressedLink;

  void _tapped() {
    final href = _pressedLink;
    _pressedLink = null;
    if (href == null) return;
    onLinkTap?.call(href);
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent) return;
    if (onLinkTap == null) return;
    final href = linkAt(entry.localPosition);
    if (href == null) return;
    _pressedLink = href;
    _tap.addPointer(event);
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

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final data = _dataOf(child);
      if (data.shown) visitor(child);
      child = data.nextSibling;
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = shownText
      ..textDirection = textDirection;
  }

  TextDirection _textDirection = TextDirection.ltr;

  /// The direction the text read out runs in.
  TextDirection get textDirection => _textDirection;

  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsSemanticsUpdate();
  }

  /// The text the page shows, paragraphs on lines of their own, without
  /// what the widgets standing in for elements show.
  String get shownText {
    if (!hasSize) return '';
    final text = DocumentText.read(_document, const []);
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
      _document.layout.inline.paragraphFor(run);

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
  void _readText() {
    final registrar = _registrar;
    if (registrar == null) return;
    final nodes = _slots.keys.toList()..sort();
    _slotNodes = nodes;
    _text = DocumentText.read(_document, nodes);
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
        existing.layoutChanged();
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
