import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/view/annotation_panel.dart';
import 'package:fluffy_pdf/src/view/field_input.dart';
import 'package:fluffy_pdf/src/view/pdf_edit.dart';
import 'package:fluffy_pdf/src/view/signature_pad.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:flutter/widgets.dart';

/// What is open over the pages to fill in a field or change an annotation.
final class EditLayer extends StatelessWidget {
  const EditLayer(this.editor, {super.key});

  final ViewEditor editor;

  List<Widget> _field(BuildContext context, OpenField open) {
    final (:field, :box) = open;
    final edit = PdfFieldEdit(editor, field, box);
    final options = editor.options;
    // A field with another name is another widget, with a state of its own.
    Widget keyed(String part, Widget child) =>
        KeyedSubtree(key: ValueKey((part, field.name)), child: child);
    if (options.fieldBuilder?.call(context, edit) case final own?) {
      return [keyed('own', own)];
    }
    if (field.kind == PdfFieldKind.signature) {
      return [keyed('sign', _signature(edit))];
    }
    final hasText = field.kind == PdfFieldKind.text || field.isEditable;
    final hasChoices =
        field.kind == PdfFieldKind.comboBox && field.choices.isNotEmpty;
    return [
      if (hasText)
        keyed(
          'text',
          edit.over(FieldInput(edit: edit, color: options.accentColor)),
        ),
      if (hasChoices)
        keyed(
          'choices',
          edit.beside(
            FieldChoices(edit),
            height:
                math.min(6.5, field.choices.length.toDouble()) *
                FieldChoices.lineHeight,
          ),
        ),
    ];
  }

  Widget _signature(PdfFieldEdit edit) => Positioned(
    left: 8,
    right: 8,
    bottom: 8,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SignaturePad(
          labels: editor.options.labels,
          onDone: (strokes) {
            unawaited(edit.sign(strokes, aspect: SignaturePad.aspect));
            edit.close();
          },
        ),
      ),
    ),
  );

  Widget _annotation(BuildContext context, PdfAnnotation annotation) {
    final edit = PdfAnnotationEdit(editor, annotation);
    final options = editor.options;
    return KeyedSubtree(
      key: ValueKey(('annotation', annotation.id)),
      child:
          options.annotationBuilder?.call(context, edit) ??
          edit.beside(
            AnnotationPanel(edit: edit, labels: options.labels),
            width: AnnotationPanel.width,
          ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([editor, editor.viewport]),
    builder: (context, _) => Stack(
      alignment: Alignment.topLeft,
      clipBehavior: Clip.hardEdge,
      children: [
        if (editor.openField case final open?) ..._field(context, open),
        if (editor.selected case final selected? when !editor.isMoving)
          _annotation(context, selected),
      ],
    ),
  );
}
