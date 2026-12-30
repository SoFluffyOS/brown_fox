import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/edit/document_edits.dart';
import 'package:fluffy_pdf/src/edit/document_writer.dart';
import 'package:fluffy_pdf/src/engine/annotation_model.dart';
import 'package:fluffy_pdf/src/engine/edit_requests.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/engine/flatten.dart';
import 'package:fluffy_pdf/src/engine/form_model.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// Reads and changes the fields and annotations of a document.
final class DocumentEditor {
  DocumentEditor(
    this.file,
    this.pages,
    this.fonts, {
    required this.onChanged,
    required this.openStates,
  });

  final PdfFile file;
  final PageTree pages;
  final FieldFonts fonts;

  /// Called with the pages whose drawings are out of date.
  final void Function(Set<int> pages) onChanged;

  /// How many states the content of a page leaves open.
  final int Function(PdfPageNode page) openStates;

  late final DocumentEdits _edits = DocumentEdits(file);
  late final FormModel _form = FormModel(file, pages, _edits, fonts);
  late final AnnotationModel _annotations = AnnotationModel(
    file,
    pages,
    _edits,
  );

  Object? answer(EditRequest request) {
    switch (request) {
      case ReadFields(:final page):
        return _form.fields(page);
      case ReadDefaults(:final names):
        return _form.defaults(names);
      case ReadAnnotations(:final page):
        return _annotations.on(page);
      case FillFields(:final values, :final pictures):
        final missing = _form.fill(values, pictures);
        if (missing.isNotEmpty) return MissingPictures(missing);
        return _state(_edits.lastPages);
      case SignField(:final name, :final strokes, :final aspect):
        _form.sign(name, strokes, aspect);
        return _state(_edits.lastPages);
      case AddAnnotation(:final annotation):
        final added = _annotations.add(annotation);
        return _state({annotation.page}, added);
      case UpdateAnnotation(:final annotation):
        final updated = _annotations.update(annotation);
        return _state({annotation.page}, updated);
      case RemoveAnnotations(:final page, :final ids):
        _annotations.remove(page, ids);
        return _state({page});
      case MoveInHistory(:final isRedo):
        return _state(switch (isRedo) {
          true => _edits.redo(),
          false => _edits.undo(),
        });
      case SaveDocument(:final isFlat):
        if (!isFlat) {
          final bytes = _edits.write();
          _edits.markSaved();
          return bytes;
        }
        final bytes = _edits.temporarily(
          () => flatten(_edits, pages, fonts, openStates),
          () => writeDocument(file),
        );
        onChanged({for (var i = 0; i < pages.length; i++) i});
        return bytes;
    }
  }

  EditState _state(Set<int> pages, [PdfAnnotation? annotation]) {
    onChanged(pages);
    return (
      pages: pages,
      canUndo: _edits.canUndo,
      canRedo: _edits.canRedo,
      hasUnsaved: _edits.hasUnsaved,
      annotation: annotation,
    );
  }
}
