import 'package:fluffy_pdf/src/view/pdf_labels.dart';
import 'package:fluffy_pdf/src/view/plain_button.dart';
import 'package:fluffy_pdf/src/view/plain_text_input.dart';
import 'package:flutter/widgets.dart';

/// Asks for the password of a document. Fits `PdfView.passwordBuilder`:
///
/// ```dart
/// PdfView(source, passwordBuilder: PdfPasswordForm.builder)
/// ```
final class PdfPasswordForm extends StatefulWidget {
  const PdfPasswordForm({
    required this.isWrong,
    required this.open,
    this.labels = const PdfLabels(),
    super.key,
  });

  static Widget builder(
    BuildContext context, {
    required bool isWrong,
    required void Function(String password) open,
  }) => PdfPasswordForm(isWrong: isWrong, open: open);

  final bool isWrong;
  final void Function(String password) open;
  final PdfLabels labels;

  @override
  State<PdfPasswordForm> createState() => _PdfPasswordFormState();
}

final class _PdfPasswordFormState extends State<PdfPasswordForm> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _open() {
    if (_text.text.isNotEmpty) widget.open(_text.text);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: PlainPanel(
      width: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Text(
              switch (widget.isWrong) {
                true => widget.labels.passwordWrong,
                false => widget.labels.passwordNeeded,
              },
              style: panelTextStyle,
            ),
          ),
          Semantics(
            label: widget.labels.password,
            child: Container(
              height: 40,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(4),
              ),
              child: PlainTextInput(
                controller: _text,
                focusNode: _focus,
                isSecret: true,
                style: const TextStyle(
                  color: Color(0xFF202020),
                  fontSize: 16,
                  decoration: TextDecoration.none,
                ),
                onSubmitted: (_) => _open(),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: PlainButton(widget.labels.open, _open),
          ),
        ],
      ),
    ),
  );
}
