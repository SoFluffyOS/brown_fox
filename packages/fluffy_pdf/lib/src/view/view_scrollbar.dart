import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/widgets.dart';

/// Shows how far into the document the view is, and moves it when dragged.
/// Says the number of the page meanwhile. Fades out while nothing moves.
final class ViewScrollbar extends StatefulWidget {
  const ViewScrollbar({
    required this.viewport,
    required this.onDrag,
    required this.onDragEnd,
    super.key,
  });

  final PdfViewport viewport;

  /// Called when a drag starts, to stop other motion.
  final VoidCallback onDrag;

  /// Called when it ends, for a view that stops at each page.
  final VoidCallback onDragEnd;

  @override
  State<ViewScrollbar> createState() => _ViewScrollbarState();
}

final class _ViewScrollbarState extends State<ViewScrollbar> {
  static const double _shortest = 48;
  static const double _margin = 3;

  /// It stands out from light and dark alike, as pages, photos and whatever the
  /// app has behind them all pass under it.
  static const Color _color = Color(0xE67A7A7A);

  /// As wide as a finger needs.
  static const double _touchWidth = 28;

  bool get _isSideways => widget.viewport.layout.isSideways;

  double _along(Offset value) => switch (_isSideways) {
    true => value.dx,
    false => value.dy,
  };

  bool _isShown = false;
  bool _isDragging = false;
  bool _isHovered = false;
  Offset _lastOffset = Offset.zero;
  Timer? _hiding;

  @override
  void initState() {
    super.initState();
    _lastOffset = widget.viewport.offset;
    widget.viewport.addListener(_changed);
  }

  @override
  void didUpdateWidget(ViewScrollbar old) {
    super.didUpdateWidget(old);
    if (identical(old.viewport, widget.viewport)) return;
    old.viewport.removeListener(_changed);
    _lastOffset = widget.viewport.offset;
    widget.viewport.addListener(_changed);
  }

  @override
  void dispose() {
    widget.viewport.removeListener(_changed);
    _hiding?.cancel();
    super.dispose();
  }

  void _changed() {
    final offset = widget.viewport.offset;
    if (offset == _lastOffset) return;
    _lastOffset = offset;
    _show();
  }

  void _show() {
    _hiding?.cancel();
    _hiding = Timer(const Duration(milliseconds: 900), _hide);
    setState(() => _isShown = true);
  }

  void _hide() {
    if (_isDragging || _isHovered) return;
    setState(() => _isShown = false);
  }

  (double, double)? _thumb() {
    final viewport = widget.viewport;
    final height = switch (_isSideways) {
      true => viewport.view.width,
      false => viewport.view.height,
    };
    final most = _along(viewport.maxOffset);
    if (most < 1 || height <= _shortest) return null;
    final track = height - _margin * 2;
    final length = math.max(_shortest, track * height / (most + height));
    final top = _margin + (track - length) * _along(viewport.offset) / most;
    return (top.clamp(_margin, _margin + track - length), length);
  }

  void _drag(DragUpdateDetails details) {
    final viewport = widget.viewport;
    final thumb = _thumb();
    if (thumb == null) return;
    final height = switch (_isSideways) {
      true => viewport.view.width,
      false => viewport.view.height,
    };
    final free = height - _margin * 2 - thumb.$2;
    if (free <= 0) return;
    final step = _along(details.delta) * _along(viewport.maxOffset) / free;
    viewport.moveTo(
      viewport.offset +
          switch (_isSideways) {
            true => Offset(step, 0),
            false => Offset(0, step),
          },
    );
  }

  void _dragStart(DragStartDetails _) {
    widget.onDrag();
    _isDragging = true;
    widget.viewport.isMoving = true;
    _show();
  }

  void _dragEnd() {
    _isDragging = false;
    widget.viewport.isMoving = false;
    widget.onDragEnd();
    _show();
  }

  void _hover({required bool isInside}) {
    _isHovered = isInside;
    _show();
  }

  /// The number of the page, beside the thumb.
  Widget _label(double middle) {
    final viewport = widget.viewport;
    const height = 32.0;
    final start = middle - height / 2;
    return Positioned(
      left: switch (_isSideways) {
        true => start - height / 2,
        false => null,
      },
      right: switch (_isSideways) {
        true => null,
        false => _touchWidth + 4,
      },
      top: switch (_isSideways) {
        true => null,
        false => start.clamp(0, viewport.view.height - height),
      },
      bottom: switch (_isSideways) {
        true => _touchWidth + 4,
        false => null,
      },
      child: IgnorePointer(
        child: Container(
          height: height,
          constraints: const BoxConstraints(minWidth: height * 2),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xE6303034),
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Text(
            '${viewport.page + 1} / ${viewport.layout.count}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 13,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumbBar() {
    final isWide = _isDragging || _isHovered;
    final thickness = switch (isWide) {
      true => 8.0,
      false => 5.0,
    };
    return AnimatedOpacity(
      opacity: switch (_isShown) {
        true => 1,
        false => 0,
      },
      // It shows up at once: frames to fade it in would compete with drawing
      // the page the view just moved to.
      duration: switch (_isShown) {
        true => Duration.zero,
        false => const Duration(milliseconds: 200),
      },
      child: Align(
        alignment: switch (_isSideways) {
          true => Alignment.bottomCenter,
          false => Alignment.centerRight,
        },
        child: Container(
          width: switch (_isSideways) {
            true => null,
            false => thickness,
          },
          height: switch (_isSideways) {
            true => thickness,
            false => null,
          },
          margin: switch (_isSideways) {
            true => const EdgeInsets.only(bottom: _margin),
            false => const EdgeInsets.only(right: _margin),
          },
          decoration: BoxDecoration(
            color: _color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final thumb = _thumb();
    if (thumb == null) return const SizedBox.shrink();
    final (start, length) = thumb;
    final isSideways = _isSideways;
    final area = switch (isSideways) {
      true => Rect.fromLTWH(
        start,
        widget.viewport.view.height - _touchWidth,
        length,
        _touchWidth,
      ),
      false => Rect.fromLTWH(
        widget.viewport.view.width - _touchWidth,
        start,
        _touchWidth,
        length,
      ),
    };
    return Stack(
      alignment: Alignment.topLeft,
      children: [
        Positioned.fromRect(
          rect: area,
          child: IgnorePointer(
            // What cannot be seen must not catch a swipe.
            ignoring: !_isShown,
            child: MouseRegion(
              onEnter: (_) => _hover(isInside: true),
              onExit: (_) => _hover(isInside: false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onPanStart: _dragStart,
                onPanUpdate: _drag,
                onPanEnd: (_) => _dragEnd(),
                onPanCancel: _dragEnd,
                child: _thumbBar(),
              ),
            ),
          ),
        ),
        if (_isDragging) _label(start + length / 2),
      ],
    );
  }
}
