import 'dart:async';

import 'package:fluffy_pdf/src/view/pdf_edit.dart';
import 'package:fluffy_pdf/src/view/plain_button.dart';
import 'package:fluffy_pdf/src/view/plain_text_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The text field over the open field of a form. What was typed goes into the
/// form when it loses the focus.
final class FieldInput extends StatefulWidget {
  const FieldInput({
    required this.edit,
    required this.color,
    super.key,
  });

  final PdfFieldEdit edit;
  final Color color;

  @override
  State<FieldInput> createState() => _FieldInputState();
}

final class _FieldInputState extends State<FieldInput> {
  late final TextEditingController _text;

  /// What it said when it was opened.
  late final String _before;
  final FocusNode _focus = FocusNode();
  bool _isDone = false;

  @override
  void initState() {
    super.initState();
    _before = _label(widget.edit.field.value);
    _text = TextEditingController(text: _before);
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _focus
      ..addListener(_focusChanged)
      ..onKeyEvent = _key
      ..requestFocus();
  }

  @override
  void dispose() {
    // Whatever takes it off the screen, what was typed counts.
    _commit();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  String _label(String value) {
    for (final choice in widget.edit.field.choices) {
      if (choice.value == value) return choice.label;
    }
    return value;
  }

  String _valueOf(String label) {
    for (final choice in widget.edit.field.choices) {
      if (choice.label == label) return choice.value;
    }
    return label;
  }

  void _focusChanged() {
    if (_focus.hasFocus || _isDone) return;
    _finish();
  }

  void _finish() {
    _commit();
    widget.edit.close();
  }

  void _commit() {
    if (_isDone) return;
    _isDone = true;
    if (_text.text == _before) return;
    final value = _valueOf(_text.text);
    unawaited(
      widget.edit.fill([
        if (value.isNotEmpty) value,
      ]),
    );
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        _isDone = true;
        widget.edit.close();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.tab:
        _commit();
        unawaited(switch (HardwareKeyboard.instance.isShiftPressed) {
          true => widget.edit.previous(),
          false => widget.edit.next(),
        });
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.edit;
    final field = edit.field;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF3F7FF),
        border: Border.all(color: widget.color),
      ),
      padding: EdgeInsets.symmetric(horizontal: 2 * edit.scale),
      alignment: Alignment.centerLeft,
      child: PlainTextInput(
        controller: _text,
        focusNode: _focus,
        isMultiline: field.isMultiline,
        isSecret: field.isPassword,
        maxLength: field.maxLength,
        cursorColor: widget.color,
        style: TextStyle(
          color: const Color(0xFF000000),
          fontSize: edit.textSize,
          height: 1.15,
        ),
        onSubmitted: (_) => _finish(),
      ),
    );
  }
}

/// What there is to choose in the open field.
final class FieldChoices extends StatelessWidget {
  const FieldChoices(this.edit, {super.key});

  static const double lineHeight = 44;

  final PdfFieldEdit edit;

  @override
  Widget build(BuildContext context) => PlainPanel(
    child: ListView.builder(
      padding: EdgeInsets.zero,
      itemExtent: lineHeight,
      itemCount: edit.field.choices.length,
      itemBuilder: (context, index) {
        final choice = edit.field.choices[index];
        final isChosen = edit.field.values.contains(choice.value);
        return Semantics(
          button: true,
          selected: isChosen,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!isChosen) unawaited(edit.fill([choice.value]));
              edit.close();
            },
            child: Container(
              color: switch (isChosen) {
                true => const Color(0x33FFFFFF),
                false => null,
              },
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              child: Text(
                choice.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: panelTextStyle,
              ),
            ),
          ),
        );
      },
    ),
  );
}
