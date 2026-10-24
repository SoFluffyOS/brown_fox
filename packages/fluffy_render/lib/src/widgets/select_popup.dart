import 'dart:math' as math;

import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The list a `<select>` drops down: its choices below it (above when there
/// is no room), the chosen one marked, picked with the pointer or with the
/// arrows and Enter; Escape or a press elsewhere closes it unchanged.
class SelectPopup extends StatefulWidget {
  const SelectPopup({
    required this.request,
    required this.anchor,
    required this.scale,
    required this.onChosen,
    required this.onClose,
    super.key,
  });

  final SelectRequest request;

  /// The select's box in the view's coordinates.
  final Rect anchor;

  /// The page's zoom, which the popup's text follows.
  final double scale;

  final void Function(int option) onChosen;
  final VoidCallback onClose;

  static const double _rowPadding = 4;
  static const double _sidePadding = 8;
  static const double _maxHeight = 320;
  static const Color _background = Color(0xFFFFFFFF);
  static const Color _border = Color(0xFFA0A0A0);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _muted = Color(0xFF8A8A8A);
  static const Color _highlight = Color(0xFF1A73E8);
  static const Color _highlightInk = Color(0xFFFFFFFF);

  @override
  State<SelectPopup> createState() => _SelectPopupState();
}

class _SelectPopupState extends State<SelectPopup> {
  final FocusNode _focus = FocusNode(debugLabel: 'SelectPopup');
  late int _active = math.max(
    0,
    widget.request.choices.indexWhere((choice) => choice.selected),
  );

  List<SelectChoice> get _choices => widget.request.choices;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _move(int direction) {
    var index = _active + direction;
    while (index >= 0 && index < _choices.length) {
      if (!_choices[index].disabled) {
        setState(() => _active = index);
        return;
      }
      index += direction;
    }
  }

  void _jump({required bool fromStart}) {
    final order = switch (fromStart) {
      true => [for (var index = 0; index < _choices.length; index++) index],
      false => [
        for (var index = _choices.length - 1; index >= 0; index--) index,
      ],
    };
    for (final index in order) {
      if (_choices[index].disabled) continue;
      setState(() => _active = index);
      return;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) _move(1);
    if (key == LogicalKeyboardKey.arrowUp) _move(-1);
    if (key == LogicalKeyboardKey.home) _jump(fromStart: true);
    if (key == LogicalKeyboardKey.end) _jump(fromStart: false);
    final chooses =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space;
    if (chooses && _choices.isNotEmpty) {
      widget.onChosen(_choices[_active].option);
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.tab) {
      widget.onClose();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = widget.request.fontSize * widget.scale;
    String? group;
    final rows = <Widget>[];
    for (var index = 0; index < _choices.length; index++) {
      final choice = _choices[index];
      if (choice.group != group && choice.group != null) {
        rows.add(_GroupRow(label: choice.group ?? '', fontSize: fontSize));
      }
      group = choice.group;
      rows.add(
        _ChoiceRow(
          choice: choice,
          active: index == _active,
          indent: choice.group != null,
          fontSize: fontSize,
          onHover: () {
            if (!choice.disabled) setState(() => _active = index);
          },
          onTap: switch (choice.disabled) {
            true => null,
            false => () => widget.onChosen(choice.option),
          },
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onClose,
            onSecondaryTap: widget.onClose,
          ),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _BelowAnchor(widget.anchor),
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _key,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: widget.anchor.width,
                  maxHeight: SelectPopup._maxHeight,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: SelectPopup._background,
                    border: Border.all(color: SelectPopup._border),
                    boxShadow: const [
                      BoxShadow(color: Color(0x40000000), blurRadius: 4),
                    ],
                  ),
                  child: SingleChildScrollView(
                    child: IntrinsicWidth(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: rows,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.label, required this.fontSize});

  final String label;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: SelectPopup._sidePadding,
      vertical: SelectPopup._rowPadding,
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        color: SelectPopup._ink,
        decoration: TextDecoration.none,
      ),
    ),
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.choice,
    required this.active,
    required this.indent,
    required this.fontSize,
    required this.onHover,
    required this.onTap,
  });

  final SelectChoice choice;
  final bool active;
  final bool indent;
  final double fontSize;
  final VoidCallback onHover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = switch ((active, choice.disabled)) {
      (_, true) => SelectPopup._muted,
      (true, false) => SelectPopup._highlightInk,
      (false, false) => SelectPopup._ink,
    };
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(
          color: switch (active && !choice.disabled) {
            true => SelectPopup._highlight,
            false => SelectPopup._background,
          },
          child: Padding(
            padding: EdgeInsets.only(
              left: switch (indent) {
                true => SelectPopup._sidePadding * 2,
                false => SelectPopup._sidePadding,
              },
              right: SelectPopup._sidePadding,
              top: SelectPopup._rowPadding,
              bottom: SelectPopup._rowPadding,
            ),
            child: Text(
              choice.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: fontSize,
                color: ink,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts the popup under its select, or over it when the view has no room
/// below, kept inside the view.
final class _BelowAnchor extends SingleChildLayoutDelegate {
  const _BelowAnchor(this.anchor);

  final Rect anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final roomBelow = size.height - anchor.bottom;
    final top = switch (roomBelow >= childSize.height ||
        roomBelow >= anchor.top) {
      true => math.min(anchor.bottom, size.height - childSize.height),
      false => math.max(0.0, anchor.top - childSize.height),
    };
    final left = math.min(anchor.left, size.width - childSize.width);
    return Offset(math.max(0, left), math.max(0, top));
  }

  @override
  bool shouldRelayout(_BelowAnchor oldDelegate) => oldDelegate.anchor != anchor;
}
