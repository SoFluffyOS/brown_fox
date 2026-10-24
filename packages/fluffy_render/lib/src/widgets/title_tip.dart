import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The small box a browser shows with an element's `title` when the
/// pointer rests on it: below and right of the pointer, kept inside the
/// view.
class TitleTip extends StatelessWidget {
  const TitleTip({required this.text, required this.at, super.key});

  final String text;

  /// The pointer, in the view's coordinates.
  final Offset at;

  static const double _fontSize = 12;
  static const double _padding = 4;
  static const double _maxWidth = 320;
  static const Offset _belowPointer = Offset(0, 20);
  static const Color _background = Color(0xFFF7F7F7);
  static const Color _border = Color(0xFFB0B0B0);
  static const Color _ink = Color(0xFF1F1F1F);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomSingleChildLayout(
      delegate: _TipLayout(at + _belowPointer),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _background,
            border: Border.all(color: _border),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 3),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(_padding),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: _fontSize,
                color: _ink,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class _TipLayout extends SingleChildLayoutDelegate {
  const _TipLayout(this.at);

  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = math.min(at.dx, size.width - childSize.width);
    // Flipped above the pointer when there is no room below it.
    final below = at.dy + childSize.height <= size.height;
    final top = switch (below) {
      true => at.dy,
      false => at.dy - childSize.height - 2 * TitleTip._belowPointer.dy,
    };
    return Offset(math.max(0, left), math.max(0, top));
  }

  @override
  bool shouldRelayout(_TipLayout oldDelegate) => oldDelegate.at != at;
}
