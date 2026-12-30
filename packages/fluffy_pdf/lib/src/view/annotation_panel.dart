import 'dart:async';

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/view/pdf_edit.dart';
import 'package:fluffy_pdf/src/view/pdf_labels.dart';
import 'package:fluffy_pdf/src/view/plain_button.dart';
import 'package:fluffy_pdf/src/view/plain_text_input.dart';
import 'package:flutter/widgets.dart';

/// The colors and buttons for the selected annotation, and the text of a note.
final class AnnotationPanel extends StatefulWidget {
  const AnnotationPanel({
    required this.edit,
    required this.labels,
    super.key,
  });

  static const double width = 288;

  final PdfAnnotationEdit edit;
  final PdfLabels labels;

  @override
  State<AnnotationPanel> createState() => _AnnotationPanelState();
}

final class _AnnotationPanelState extends State<AnnotationPanel> {
  static const List<Color> _colors = [
    Color(0xFFFFD400),
    Color(0xFF6BD66B),
    Color(0xFF5AB8FF),
    Color(0xFFFF8FB1),
    Color(0xFFFF5A47),
  ];

  late final TextEditingController _text = TextEditingController(
    text: widget.edit.annotation.text,
  );
  final FocusNode _focus = FocusNode();
  bool _isGone = false;

  bool get _isNote => widget.edit.annotation.kind == PdfAnnotationKind.note;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    // A new note is there to be written.
    if (_isNote && widget.edit.annotation.text.isEmpty) _focus.requestFocus();
  }

  @override
  void dispose() {
    _commit();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _commit();
  }

  void _commit() {
    if (_isGone || _text.text == widget.edit.annotation.text) return;
    unawaited(
      widget.edit.update(
        text: _text.text,
      ),
    );
  }

  void _paint(Color color) => unawaited(
    widget.edit.update(
      color: color,
      text: _text.text,
    ),
  );

  void _delete() {
    _isGone = true;
    unawaited(widget.edit.remove());
  }

  Widget _dot(Color color) {
    final isUsed = color.toARGB32() == widget.edit.annotation.color;
    return Semantics(
      button: true,
      selected: isUsed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _paint(color),
        child: Container(
          width: 20,
          height: 20,
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: switch (isUsed) {
              true => Border.all(color: panelTextColor, width: 2),
              false => null,
            },
          ),
        ),
      ),
    );
  }

  Widget _note() => Container(
    width: double.infinity,
    height: 110,
    margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: const Color(0xFFFFFFFF),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Stack(
      children: [
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, _) => Visibility(
            visible: value.text.isEmpty,
            child: Text(
              widget.labels.writeNote,
              style: _noteStyle.copyWith(color: const Color(0x80000000)),
            ),
          ),
        ),
        Positioned.fill(
          child: PlainTextInput(
            controller: _text,
            focusNode: _focus,
            isMultiline: true,
            style: _noteStyle,
          ),
        ),
      ],
    ),
  );

  static const TextStyle _noteStyle = TextStyle(
    color: Color(0xFF202020),
    fontSize: 14,
    height: 1.3,
    decoration: TextDecoration.none,
  );

  @override
  Widget build(BuildContext context) => PlainPanel(
    width: AnnotationPanel.width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SizedBox(width: 6),
            for (final color in _colors) _dot(color),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: PlainButton(widget.labels.delete, _delete),
              ),
            ),
          ],
        ),
        if (_isNote) _note(),
      ],
    ),
  );
}
