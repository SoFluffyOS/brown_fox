import 'dart:async';

import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_view_controller.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:flutter/widgets.dart';

/// The table of contents of the document in the view that [controller] is for.
/// A tap goes to where an entry leads, or opens and closes what is below it.
final class PdfOutline extends StatefulWidget {
  const PdfOutline(
    this.controller, {
    this.onLink,
    this.textStyle = const TextStyle(color: Color(0xFF202020), fontSize: 14),
    this.empty = const SizedBox.shrink(),
    super.key,
  });

  final PdfViewController controller;

  /// Called for entries that lead out of the document.
  final void Function(String uri)? onLink;
  final TextStyle textStyle;

  /// Shown for a document without a table of contents.
  final Widget empty;

  @override
  State<PdfOutline> createState() => _PdfOutlineState();
}

final class _PdfOutlineState extends State<PdfOutline> {
  PdfDocument? _document;
  List<OutlineNode>? _nodes;
  final Set<OutlineNode> _opened = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_read);
    _read();
  }

  @override
  void didUpdateWidget(PdfOutline old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    old.controller.removeListener(_read);
    widget.controller.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_read);
    super.dispose();
  }

  void _read() {
    final document = widget.controller.document;
    if (identical(document, _document)) return;
    _document = document;
    _nodes = null;
    _opened.clear();
    if (document == null) return;
    unawaited(
      document.outline().then((nodes) {
        if (!mounted || !identical(document, _document)) return;
        setState(() {
          _nodes = nodes;
          // A single title over everything only hides the rest.
          if (nodes case [final only]) _opened.add(only);
        });
      }, onError: (_) {}),
    );
  }

  /// The entries that can be seen, and how deep each is.
  List<(OutlineNode, int)> _shown() {
    final shown = <(OutlineNode, int)>[];
    void add(List<OutlineNode> nodes, int depth) {
      for (final node in nodes) {
        shown.add((node, depth));
        if (_opened.contains(node)) add(node.children, depth + 1);
      }
    }

    add(_nodes ?? const [], 0);
    return shown;
  }

  void _toggle(OutlineNode node) => setState(() {
    if (!_opened.add(node)) _opened.remove(node);
  });

  void _go(OutlineNode node) {
    if (node.uri case final uri?) {
      widget.onLink?.call(uri);
      return;
    }
    if (node.page < 0) return _toggle(node);
    widget.controller.jumpToPage(node.page, x: node.x, y: node.y);
  }

  Widget _line(OutlineNode node, int depth) {
    final isOpen = _opened.contains(node);
    final hasMore = node.children.isNotEmpty;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 16.0 * depth),
      child: Row(
        children: [
          Semantics(
            button: hasMore,
            expanded: switch (hasMore) {
              true => isOpen,
              false => null,
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: switch (hasMore) {
                true => () => _toggle(node),
                false => null,
              },
              child: SizedBox(
                width: 36,
                height: 40,
                child: Visibility(
                  visible: hasMore,
                  child: CustomPaint(
                    painter: _Arrow(
                      widget.textStyle.color ?? const Color(0xFF202020),
                      isOpen: isOpen,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _go(node),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: 10,
                  bottom: 10,
                  end: 12,
                ),
                child: Text(
                  node.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: widget.textStyle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _nodes;
    if (nodes != null && nodes.isEmpty) return widget.empty;
    final shown = _shown();
    return ListView.builder(
      itemCount: shown.length,
      itemBuilder: (context, index) {
        final (node, depth) = shown[index];
        return _line(node, depth);
      },
    );
  }
}

final class _Arrow extends CustomPainter {
  const _Arrow(this.color, {required this.isOpen});

  final Color color;
  final bool isOpen;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const arm = 4.0;
    final path = switch (isOpen) {
      true =>
        Path()
          ..moveTo(center.dx - arm, center.dy - arm / 2)
          ..lineTo(center.dx, center.dy + arm / 2)
          ..lineTo(center.dx + arm, center.dy - arm / 2),
      false =>
        Path()
          ..moveTo(center.dx - arm / 2, center.dy - arm)
          ..lineTo(center.dx + arm / 2, center.dy)
          ..lineTo(center.dx - arm / 2, center.dy + arm),
    };
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_Arrow old) => old.isOpen != isOpen || old.color != color;
}
