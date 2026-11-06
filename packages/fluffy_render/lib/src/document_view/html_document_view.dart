import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/document_highlight.dart';
import 'package:fluffy_render/src/document_view/document_selection_delegate.dart';
import 'package:fluffy_render/src/document_view/document_source.dart';
import 'package:fluffy_render/src/document_view/highlight_style.dart';
import 'package:fluffy_render/src/document_view/html_document_controller.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:fluffy_render/src/document_view/html_slot_element.dart';
import 'package:fluffy_render/src/document_view/render_html_document.dart';
import 'package:fluffy_render/src/document_view/text_style_sheet.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Picks the widget to draw in place of [element] and everything in it, or
/// `null` to draw the element as HTML.
typedef HtmlSlotBuilder = HtmlSlot? Function(HtmlSlotElement element);

/// A static HTML document drawn as tall as it is, for hosts that show
/// rendered markup among other widgets, as a chat message or a Markdown
/// preview does: no script runs, the host's text style and style sheet
/// style it, and the host may draw widgets in place of elements.
///
/// Under a [SelectionArea] or [SelectableRegion] its text can be selected
/// with the text of those widgets, in the order the document reads.
class HtmlDocumentView extends StatefulWidget {
  const HtmlDocumentView({
    required this.html,
    this.styleSheet = '',
    this.textStyle,
    this.slotBuilder,
    this.onLinkTap,
    this.fonts,
    this.format,
    this.controller,
    this.highlight,
    this.highlightStyle = const HighlightStyle.boxModel(),
    super.key,
  });

  /// The markup, a fragment or a whole document, or the text in [format].
  final String html;

  /// The format [html] is in when it is not HTML: Markdown with
  /// fluffy_markdown's `MarkdownFormat`, whose builder makes the elements
  /// straight from the text and, as the text grows or changes, makes again
  /// only the blocks the change reaches. fluffy_render knows formats only
  /// through this interface, so it depends on none of them.
  final DocumentFormat? format;

  /// Reads the builder of the document and what the selection runs
  /// through, for the host.
  final HtmlDocumentController? controller;

  /// The element outlined over the page, found again in each document the
  /// view makes; [controller] reveals it.
  final DocumentHighlight? highlight;

  /// How [highlight] is drawn.
  final HighlightStyle highlightStyle;

  /// The host's CSS, after the user agent's and the text style's.
  final String styleSheet;

  /// The text style of the page, over the [DefaultTextStyle] around it.
  final TextStyle? textStyle;

  final HtmlSlotBuilder? slotBuilder;

  /// Called with the `href` of a link that was tapped, as written.
  final void Function(String href)? onLinkTap;

  /// How CSS font families map to Flutter's; one shared by every view when
  /// unset.
  final FontResolver? fonts;

  /// The resolver views share when they are given none.
  static final FontResolver sharedFonts = FontResolver();

  /// The atoms and computed styles every view's page shares: views of
  /// pages that look alike, as the messages of a chat, hold their styles
  /// once.
  static final AtomTable sharedAtoms = documentAtoms();
  static final StylePool sharedStyles = StylePool();

  /// The text styles of views over [sharedAtoms] and [sharedStyles], for
  /// each font resolver and device scale: what they keep is measured in the
  /// pixels of one screen, so views on screens of different pixel ratios
  /// keep their own.
  static final Expando<Map<double, TextStyleBuilder>> _sharedTextStyles =
      Expando();

  static TextStyleBuilder textStylesFor(
    FontResolver fonts, {
    double scale = 1,
  }) {
    final byScale = _sharedTextStyles[fonts] ??= {};
    return byScale[scale] ??= TextStyleBuilder(
      sharedAtoms,
      fonts,
      deviceScale: scale,
    );
  }

  @override
  State<HtmlDocumentView> createState() => _HtmlDocumentViewState();
}

typedef _Slot = ({int node, HtmlSlot slot});

class _HtmlDocumentViewState extends State<HtmlDocumentView> {
  DocumentSource? _source;
  List<_Slot> _slots = const [];
  final DocumentSelectionDelegate _selection = DocumentSelectionDelegate();
  HtmlSlotBuilder? _builtWith;

  @override
  void dispose() {
    _source?.dispose();
    _selection.dispose();
    super.dispose();
  }

  FontResolver get _fonts => widget.fonts ?? HtmlDocumentView.sharedFonts;

  DocumentSource _sourceFor(BuildContext context) {
    final sheets = _sheetsFor(context);
    final current = _source;
    final remake =
        current == null ||
        !identical(current.fonts, _fonts) ||
        current.format != widget.format;
    if (!remake) {
      final builderChanged = !identical(_builtWith, widget.slotBuilder);
      if (current.html != widget.html) {
        final kept = current.update(widget.html);
        current.setSheets(sheets);
        _collectSlots(
          current,
          from: switch (builderChanged) {
            true => 0,
            false => kept,
          },
        );
        return current;
      }
      current.setSheets(sheets);
      if (builderChanged) _collectSlots(current);
      return current;
    }
    current?.dispose();
    final source = DocumentSource(
      html: widget.html,
      sheets: sheets,
      fonts: _fonts,
      atoms: HtmlDocumentView.sharedAtoms,
      stylePool: HtmlDocumentView.sharedStyles,
      textStyles: HtmlDocumentView.textStylesFor(_fonts),
      format: widget.format,
    );
    _slots = const [];
    _collectSlots(source);
    _source = source;
    return source;
  }

  List<String> _sheetsFor(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.textStyle);
    return [TextStyleSheet.of(style), widget.styleSheet];
  }

  /// Asks the builder about every element, in document order, and skips
  /// what is inside an element a widget stands in for.
  ///
  /// With [from], the first node an update made again, the widgets of the
  /// elements before it stay as they were, the same objects, so Flutter
  /// builds none of them again, and only the elements from [from] on are
  /// asked about.
  void _collectSlots(DocumentSource source, {int from = 0}) {
    _builtWith = widget.slotBuilder;
    final builder = widget.slotBuilder;
    if (builder == null) {
      _slots = const [];
      return;
    }
    final document = source.document;
    final arena = document.arena;
    final element = HtmlSlotElement(arena, 0);
    final found = <_Slot>[];
    late void Function(int node) visitChildren;
    void visitChild(int child) {
      if (!arena.isElement(child)) return;
      final slot = builder(element..moveTo(child));
      if (slot != null) {
        found.add((node: child, slot: slot));
        return;
      }
      visitChildren(child);
    }

    visitChildren = (node) {
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        visitChild(child);
        child = arena.nextSiblingIdx[child];
      }
    };

    final keeps =
        from > 0 && from <= arena.length && _keepsSlotsBefore(arena, from);
    switch (keeps) {
      case true:
        found.addAll(_slots.where((slot) => slot.node < from));
        // What the update made follows the kept nodes: the nodes from
        // [from] on are the children of the cut's ancestors after them,
        // each made after its kept siblings.
        for (var node = from; node < arena.length; node++) {
          if (arena.parentIdx[node] < from) visitChild(node);
        }
      case false:
        visitChildren(0);
    }
    final changed =
        found.length != _slots.length ||
        [
          for (var index = 0; index < found.length; index++)
            found[index].node != _slots[index].node ||
                found[index].slot.placement != _slots[index].slot.placement,
        ].any((differs) => differs);
    if (changed) {
      for (final slot in [..._slots, ...found]) {
        if (slot.node < arena.length) {
          arena.markDirty(slot.node, DirtyFlags.layout);
        }
      }
      document.notifyChanged();
    }
    _slots = found;
  }

  /// Whether the widgets of the elements before [from] can stay: none of
  /// them holds a node the update made again.
  bool _keepsSlotsBefore(DocumentArena arena, int from) {
    for (final (:node, slot: _) in _slots) {
      if (node >= from) continue;
      if (node + arena.subtreeSize[node] > from) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final source = _sourceFor(context);
    final selectable = SelectionContainer.maybeOf(context) != null;
    final selectionColor =
        DefaultSelectionStyle.of(context).selectionColor ??
        const Color(0x663390FF);
    final view = _DocumentRender(
      source: source,
      onLinkTap: widget.onLinkTap,
      selectionDelegate: switch (selectable) {
        true => _selection,
        false => null,
      },
      selectionColor: selectionColor,
      controller: widget.controller,
      highlight: widget.highlight,
      highlightStyle: widget.highlightStyle,
      children: [
        for (final (:node, :slot) in _slots)
          _SlotData(
            key: ValueKey(node),
            node: node,
            placement: slot.placement,
            child: slot.child,
          ),
      ],
    );
    if (!selectable) return view;
    return SelectionContainer(delegate: _selection, child: view);
  }
}

class _DocumentRender extends MultiChildRenderObjectWidget {
  const _DocumentRender({
    required this.source,
    required this.onLinkTap,
    required this.selectionDelegate,
    required this.selectionColor,
    required this.controller,
    required this.highlight,
    required this.highlightStyle,
    super.children,
  });

  final DocumentSource source;
  final void Function(String href)? onLinkTap;
  final DocumentSelectionDelegate? selectionDelegate;
  final Color selectionColor;
  final HtmlDocumentController? controller;
  final DocumentHighlight? highlight;
  final HighlightStyle highlightStyle;

  SelectionRegistrar? _registrarOf(BuildContext context) =>
      switch (selectionDelegate) {
        null => null,
        _ => SelectionContainer.maybeOf(context),
      };

  @override
  RenderHtmlDocument createRenderObject(BuildContext context) {
    final render =
        RenderHtmlDocument(
            source: source,
            onLinkTap: onLinkTap,
            registrar: _registrarOf(context),
            selectionDelegate: selectionDelegate,
            selectionColor: selectionColor,
            viewportHeight: MediaQuery.maybeSizeOf(context)?.height ?? 600,
          )
          ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr
          ..highlight = highlight
          ..highlightStyle = highlightStyle;
    controller?.attach(render);
    return render;
  }

  @override
  void didUnmountRenderObject(RenderHtmlDocument renderObject) {
    controller?.detach(renderObject);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlDocument renderObject,
  ) {
    renderObject
      ..source = source
      ..onLinkTap = onLinkTap
      ..registrar = _registrarOf(context)
      ..selectionDelegate = selectionDelegate
      ..selectionColor = selectionColor
      ..viewportHeight = MediaQuery.maybeSizeOf(context)?.height ?? 600
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr
      ..highlight = highlight
      ..highlightStyle = highlightStyle;
    controller?.attach(renderObject);
  }
}

class _SlotData extends ParentDataWidget<HtmlSlotParentData> {
  const _SlotData({
    required this.node,
    required this.placement,
    required super.child,
    super.key,
  });

  final int node;
  final HtmlSlotPlacement placement;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData;
    if (data is! HtmlSlotParentData) return;
    if (data.node == node && data.placement == placement) return;
    data
      ..node = node
      ..placement = placement;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _DocumentRender;
}
