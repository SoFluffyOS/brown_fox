import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/view/edit_layer.dart';
import 'package:fluffy_pdf/src/view/pdf_edit.dart';
import 'package:fluffy_pdf/src/view/pdf_labels.dart';
import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Builds what a field is filled in with, or returns null for the one of the
/// package.
typedef PdfFieldBuilder =
    Widget? Function(BuildContext context, PdfFieldEdit edit);

/// Builds what an annotation is changed with, or returns null for the one of
/// the package.
typedef PdfAnnotationBuilder =
    Widget? Function(BuildContext context, PdfAnnotationEdit edit);

/// Lets people fill in forms and mark text in a `PdfView`:
///
/// ```dart
/// PdfView(source, editing: const PdfEditing())
/// ```
///
/// A view without it only shows them, and an app that never uses it does not
/// carry its code.
///
/// The package brings a text field, lists, a sheet to sign on and buttons for
/// marks. [fieldBuilder] and [annotationBuilder] put others in their place.
/// What they build lies in a [Stack] as large as the view, so it can be a
/// [Positioned]; [PdfEdit.over] and [PdfEdit.beside] make the usual ones.
@immutable
final class PdfEditing {
  const PdfEditing({
    this.canFillForms = true,
    this.canAnnotate = true,
    this.author = '',
    this.fieldBuilder,
    this.annotationBuilder,
    this.onFieldChanged,
    this.onFieldFocused,
    this.onAnnotationSelected,
    this.fieldColor = const Color(0x1F2F7CF6),
    this.accentColor = const Color(0xFF2F7CF6),
    this.labels = const PdfLabels(),
  });

  /// Whether the fields of a form can be filled in. `PdfDocument.save` has
  /// what was.
  final bool canFillForms;

  /// Whether a tap selects highlights and notes to change them, and the
  /// buttons for selected text can mark it.
  final bool canAnnotate;

  /// Who new annotations are from.
  final String author;

  /// Asked for text fields, combo boxes and signatures. The others are filled
  /// in with a tap.
  final PdfFieldBuilder? fieldBuilder;
  final PdfAnnotationBuilder? annotationBuilder;

  /// Called with a field after it was filled in here.
  final void Function(PdfFormField field)? onFieldChanged;

  /// Called when a field is opened to be filled in, and with null when it is
  /// closed.
  final void Function(PdfFormField? field)? onFieldFocused;
  final void Function(PdfAnnotation? annotation)? onAnnotationSelected;

  /// Lies over the fields that can be filled in.
  final Color fieldColor;

  /// Around what is being changed.
  final Color accentColor;

  /// The words on buttons, to translate them.
  final PdfLabels labels;

  // The view gets to the code for editing only through these two. Without a
  // [PdfEditing] in the app, the compiler leaves all of it out.

  @internal
  ViewEditor edit(
    PdfDocument document,
    PdfViewport viewport,
    SelectionDriver driver,
  ) => ViewEditor(document, viewport, driver, this);

  @internal
  Widget layer(ViewEditor editor) => EditLayer(editor);
}
