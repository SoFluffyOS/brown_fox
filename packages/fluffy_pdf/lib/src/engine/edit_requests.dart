import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';

/// What can be asked of the editor of a document.
sealed class EditRequest {
  const EditRequest();
}

/// Asks for the fields of a page, or of the document if [page] is -1.
final class ReadFields extends EditRequest {
  const ReadFields(this.page);

  final int page;
}

/// Fills in fields. The answer is an [EditState], or [MissingPictures].
final class FillFields extends EditRequest {
  const FillFields(this.values, this.pictures);

  final Map<String, List<String>> values;
  final Map<TextPicture, PictureMask> pictures;
}

/// Asks for the values that fields have when a form is cleared.
final class ReadDefaults extends EditRequest {
  const ReadDefaults(this.names);

  /// Null for all.
  final List<String>? names;
}

final class SignField extends EditRequest {
  const SignField(this.name, this.strokes, this.aspect);

  final String name;
  final List<List<double>> strokes;
  final double aspect;
}

final class ReadAnnotations extends EditRequest {
  const ReadAnnotations(this.page);

  final int page;
}

/// Adds an annotation. The answer has it with its id.
final class AddAnnotation extends EditRequest {
  const AddAnnotation(this.annotation);

  final PdfAnnotation annotation;
}

final class UpdateAnnotation extends EditRequest {
  const UpdateAnnotation(this.annotation);

  final PdfAnnotation annotation;
}

final class RemoveAnnotations extends EditRequest {
  const RemoveAnnotations(this.page, this.ids);

  final int page;
  final Set<int> ids;
}

final class MoveInHistory extends EditRequest {
  const MoveInHistory({required this.isRedo});

  final bool isRedo;
}

/// Asks for the bytes of the document with its changes.
final class SaveDocument extends EditRequest {
  const SaveDocument({required this.isFlat});

  /// Whether fields and annotations become part of the pages.
  final bool isFlat;
}

/// How things stand after a change. [pages] look different now.
typedef EditState = ({
  Set<int> pages,
  bool canUndo,
  bool canRedo,
  bool hasUnsaved,
  PdfAnnotation? annotation,
});

/// The answer when text has letters that no font of the document has.
final class MissingPictures {
  const MissingPictures(this.texts);

  final Set<TextPicture> texts;
}
