import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A place to type that looks like nothing by itself.
final class PlainTextInput extends StatefulWidget {
  const PlainTextInput({
    required this.controller,
    required this.focusNode,
    required this.style,
    this.isMultiline = false,
    this.isSecret = false,
    this.isNumber = false,
    this.align = TextAlign.start,
    this.maxLength,
    this.cursorColor = const Color(0xFF2F7CF6),
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final TextStyle style;
  final bool isMultiline;
  final bool isSecret;
  final bool isNumber;
  final TextAlign align;
  final int? maxLength;
  final Color cursorColor;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PlainTextInput> createState() => _PlainTextInputState();
}

final class _PlainTextInputState extends State<PlainTextInput> {
  final GlobalKey<EditableTextState> _key = GlobalKey();

  void _place(TapDownDetails details) {
    if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
    _key.currentState?.renderEditable.selectPositionAt(
      from: details.globalPosition,
      cause: SelectionChangedCause.tap,
    );
  }

  void _selectWord(TapDownDetails details) =>
      _key.currentState?.renderEditable.selectWordsInRange(
        from: details.globalPosition,
        cause: SelectionChangedCause.doubleTap,
      );

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: _place,
    onDoubleTapDown: _selectWord,
    onDoubleTap: () {},
    child: EditableText(
      key: _key,
      controller: widget.controller,
      focusNode: widget.focusNode,
      style: widget.style,
      cursorColor: widget.cursorColor,
      backgroundCursorColor: widget.cursorColor.withValues(alpha: 0.3),
      selectionColor: widget.cursorColor.withValues(alpha: 0.3),
      obscureText: widget.isSecret,
      autocorrect: false,
      textAlign: widget.align,
      maxLines: switch (widget.isMultiline) {
        true => null,
        false => 1,
      },
      expands: widget.isMultiline,
      keyboardType: switch (widget.isMultiline) {
        true => TextInputType.multiline,
        false when widget.isNumber => TextInputType.number,
        false => TextInputType.text,
      },
      inputFormatters: [
        if (widget.isNumber) FilteringTextInputFormatter.digitsOnly,
        if (widget.maxLength case final most? when most > 0)
          LengthLimitingTextInputFormatter(most),
      ],
      onSubmitted: widget.onSubmitted,
    ),
  );
}
