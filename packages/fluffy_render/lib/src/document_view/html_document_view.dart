import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_selection_delegate.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:fluffy_render/src/document_view/html_slot_element.dart';
import 'package:fluffy_render/src/document_view/render_html_document.dart';
import 'package:fluffy_render/src/document_view/slot_sizes.dart';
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
    super.key,
  });

  /// The markup, a fragment or a whole document.
  final String html;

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

  @override
  State<HtmlDocumentView> createState() => _HtmlDocumentViewState();
}

typedef _Slot = ({int node, HtmlSlot slot});

class _HtmlDocumentViewState extends State<HtmlDocumentView> {
  FluffyDocument? _document;
  SlotSizes _slotSizes = SlotSizes();
  List<_Slot> _slots = const [];
  final DocumentSelectionDelegate _selection = DocumentSelectionDelegate();
  String? _sheet;

  /// What the page was parsed and styled from, to tell what changed.
  String? _parsedHtml;
  FontResolver? _parsedFonts;
  HtmlSlotBuilder? _builtWith;

  @override
  void dispose() {
    _document?.dispose();
    _selection.dispose();
    super.dispose();
  }

  FontResolver get _fonts => widget.fonts ?? HtmlDocumentView.sharedFonts;

  FluffyDocument _documentFor(BuildContext context) {
    final sheet = _sheetFor(context);
    final current = _document;
    final reparse =
        current == null ||
        _parsedHtml != widget.html ||
        !identical(_parsedFonts, _fonts);
    if (!reparse) {
      if (sheet.join('\n') != _sheet) {
        _sheet = sheet.join('\n');
        current.extraSheets
          ..clear()
          ..addAll(sheet);
        current
          ..reloadStyles()
          ..notifyChanged();
      }
      if (!identical(_builtWith, widget.slotBuilder)) _collectSlots(current);
      return current;
    }
    current?.dispose();
    _slotSizes = SlotSizes();
    final document = FluffyDocument(
      fonts: _fonts,
      replacedSizes: _slotSizes,
      styleOnDemand: false,
      capacity: _capacityFor(widget.html),
      atoms: HtmlDocumentView.sharedAtoms,
      stylePool: HtmlDocumentView.sharedStyles,
    );
    document
      ..extraSheets.addAll(sheet)
      ..parse(StringSourceText(widget.html));
    _collectSlots(document);
    document.applyStyles();
    _document = document;
    _parsedHtml = widget.html;
    _parsedFonts = _fonts;
    _sheet = sheet.join('\n');
    return document;
  }

  /// Room for about a node per dozen characters of markup, so a chat
  /// message of a few lines does not hold lanes for a thousand nodes.
  static int _capacityFor(String html) => (html.length ~/ 12).clamp(64, 1024);

  List<String> _sheetFor(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.textStyle);
    return [TextStyleSheet.of(style), widget.styleSheet];
  }

  /// Asks the builder about every element, in document order, and skips
  /// what is inside an element a widget stands in for.
  void _collectSlots(FluffyDocument document) {
    _builtWith = widget.slotBuilder;
    final builder = widget.slotBuilder;
    if (builder == null) {
      _slots = const [];
      return;
    }
    final arena = document.arena;
    final found = <_Slot>[];
    final element = HtmlSlotElement(arena, 0);
    void visit(int node) {
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        if (arena.isElement(child)) {
          final slot = builder(element..moveTo(child));
          if (slot != null) {
            found.add((node: child, slot: slot));
          } else {
            visit(child);
          }
        }
        child = arena.nextSiblingIdx[child];
      }
    }

    visit(0);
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

  @override
  Widget build(BuildContext context) {
    final document = _documentFor(context);
    final selectable = SelectionContainer.maybeOf(context) != null;
    final selectionColor =
        DefaultSelectionStyle.of(context).selectionColor ??
        const Color(0x663390FF);
    final view = _DocumentRender(
      document: document,
      slotSizes: _slotSizes,
      onLinkTap: widget.onLinkTap,
      selectionDelegate: switch (selectable) {
        true => _selection,
        false => null,
      },
      selectionColor: selectionColor,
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
    required this.document,
    required this.slotSizes,
    required this.onLinkTap,
    required this.selectionDelegate,
    required this.selectionColor,
    super.children,
  });

  final FluffyDocument document;
  final SlotSizes slotSizes;
  final void Function(String href)? onLinkTap;
  final DocumentSelectionDelegate? selectionDelegate;
  final Color selectionColor;

  SelectionRegistrar? _registrarOf(BuildContext context) =>
      switch (selectionDelegate) {
        null => null,
        _ => SelectionContainer.maybeOf(context),
      };

  @override
  RenderHtmlDocument createRenderObject(BuildContext context) =>
      RenderHtmlDocument(
        document: document,
        slotSizes: slotSizes,
        onLinkTap: onLinkTap,
        registrar: _registrarOf(context),
        selectionDelegate: selectionDelegate,
        selectionColor: selectionColor,
        viewportHeight: MediaQuery.maybeSizeOf(context)?.height ?? 600,
      )..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlDocument renderObject,
  ) {
    renderObject
      ..document = document
      ..slotSizes = slotSizes
      ..onLinkTap = onLinkTap
      ..registrar = _registrarOf(context)
      ..selectionDelegate = selectionDelegate
      ..selectionColor = selectionColor
      ..viewportHeight = MediaQuery.maybeSizeOf(context)?.height ?? 600
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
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
