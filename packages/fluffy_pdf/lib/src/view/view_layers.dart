import 'dart:async';

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/view/page_semantics.dart';
import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/selection_handles.dart';
import 'package:fluffy_pdf/src/view/selection_toolbar.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// What lies over the pages: the handles and buttons of the selection, and
/// what screen readers are told.
final class ViewLayers extends StatefulWidget {
  const ViewLayers({
    required this.viewport,
    required this.driver,
    required this.handleColor,
    required this.linksOf,
    required this.onLink,
    required this.toolbarBuilder,
    required this.pageOverlayBuilder,
    required this.editor,
    super.key,
  });

  final PdfViewport viewport;
  final SelectionDriver driver;
  final Color handleColor;
  final List<PageLink>? Function(int page) linksOf;
  final void Function(PageLink link) onLink;
  final PdfToolbarBuilder? toolbarBuilder;
  final Widget? Function(BuildContext context, int page)? pageOverlayBuilder;
  final ViewEditor? editor;

  @override
  State<ViewLayers> createState() => _ViewLayersState();
}

final class _ViewLayersState extends State<ViewLayers> {
  late Listenable _changes;
  PageSemantics? _semantics;

  @override
  void initState() {
    super.initState();
    _follow();
    SemanticsBinding.instance.addSemanticsEnabledListener(_semanticsChanged);
  }

  @override
  void didUpdateWidget(ViewLayers old) {
    super.didUpdateWidget(old);
    _semantics = null;
    _follow();
  }

  @override
  void dispose() {
    SemanticsBinding.instance.removeSemanticsEnabledListener(_semanticsChanged);
    super.dispose();
  }

  void _follow() => _changes = Listenable.merge([
    widget.viewport,
    widget.driver,
    widget.driver.selection,
    widget.editor,
  ]);

  void _semanticsChanged() => setState(() {});

  /// Lines are found again when the view rests, not for every frame.
  PageSemantics _describe() {
    final known = _semantics;
    if (known != null && widget.viewport.isMoving) return known;
    return _semantics = PageSemantics(
      viewport: widget.viewport,
      textOf: widget.driver.selection.textOf,
      linksOf: widget.linksOf,
      onLink: widget.onLink,
      fieldsOf: switch (widget.editor) {
        final editor? when editor.canFill => editor.fieldsOn,
        _ => (_) => const [],
      },
      onField: (box) => unawaited(
        widget.editor?.tap(
          box.page,
          Offset((box.left + box.right) / 2, (box.top + box.bottom) / 2),
        ),
      ),
    );
  }

  Offset _toView(Offset global) => switch (context.findRenderObject()) {
    final RenderBox box => box.globalToLocal(global),
    _ => global,
  };

  /// From the finger on a handle to the middle of the line of text above it.
  Offset _grip = Offset.zero;

  Widget _handle(Rect edge, {required bool isStart}) {
    final driver = widget.driver;
    const extent = SelectionHandle.extent;
    return Positioned(
      key: ValueKey(isStart),
      left: switch (isStart) {
        true => edge.left - extent,
        false => edge.left,
      },
      top: edge.bottom,
      width: extent,
      height: extent,
      child: SelectionHandle(
        isStart: isStart,
        color: widget.handleColor,
        onStart: (global) {
          _grip = edge.center - _toView(global);
          driver.grab(isStart: isStart);
        },
        onDrag: (global) => driver.dragTo(_toView(global) + _grip),
        onEnd: driver.end,
      ),
    );
  }

  Widget _toolbar(BuildContext context, SelectionEdges edges) {
    final driver = widget.driver;
    final view = Offset.zero & widget.viewport.view;
    final start = edges.start ?? view.topCenter & Size.zero;
    final end = edges.end ?? view.bottomCenter & Size.zero;
    final anchors = switch (driver.menuPosition) {
      final position? => TextSelectionToolbarAnchors(primaryAnchor: position),
      _ => TextSelectionToolbarAnchors(
        primaryAnchor: Offset((start.left + end.left) / 2, start.top - 8),
        secondaryAnchor: Offset(
          (start.left + end.left) / 2,
          end.bottom + SelectionHandle.extent / 2,
        ),
      ),
    };
    final items = [
      ContextMenuButtonItem(
        type: ContextMenuButtonType.copy,
        onPressed: () {
          unawaited(driver.copy());
          driver.hideToolbar();
        },
      ),
      ContextMenuButtonItem(
        type: ContextMenuButtonType.selectAll,
        onPressed: () => unawaited(driver.selection.selectAll()),
      ),
      if (widget.editor case final editor? when editor.canAnnotate)
        for (final (kind, label) in [
          (PdfAnnotationKind.highlight, editor.options.labels.highlight),
          (PdfAnnotationKind.underline, editor.options.labels.underline),
        ])
          ContextMenuButtonItem(
            label: label,
            onPressed: () => unawaited(editor.markSelection(kind)),
          ),
    ];
    return Positioned.fill(
      child:
          widget.toolbarBuilder?.call(context, anchors, items) ??
          SelectionToolbar(anchors, items),
    );
  }

  /// What the app puts over the pages in view.
  List<Widget> _overlays(BuildContext context) {
    final build = widget.pageOverlayBuilder;
    if (build == null) return const [];
    final viewport = widget.viewport;
    final (from, to) = viewport.visiblePages;
    return [
      for (var page = from; page <= to; page++)
        if (build(context, page) case final overlay?)
          Positioned.fromRect(
            key: ValueKey(('page', page)),
            rect: viewport.pageRect(page),
            child: overlay,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final driver = widget.driver;
      final viewport = widget.viewport;
      final isDescribed = SemanticsBinding.instance.semanticsEnabled;
      final hasHandles = driver.hasHandles;
      final hasToolbar = driver.hasToolbar && !viewport.isMoving;
      final edges = switch (hasHandles || hasToolbar) {
        true => findEdges(viewport, driver.selection),
        false => (start: null, end: null),
      };
      return Stack(
        alignment: Alignment.topLeft,
        clipBehavior: Clip.hardEdge,
        children: [
          if (isDescribed)
            Positioned.fill(child: CustomPaint(painter: _describe())),
          ..._overlays(context),
          if (hasHandles)
            if (edges.start case final start?) _handle(start, isStart: true),
          if (hasHandles)
            if (edges.end case final end?) _handle(end, isStart: false),
          if (hasToolbar) _toolbar(context, edges),
        ],
      );
    },
  );
}
