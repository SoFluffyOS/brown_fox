import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/edit/document_edits.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// The numbers of the annotations on the page at [index]. Those that stand in
/// the page itself are given one, which changes nothing about the document.
List<int> annotationNumbers(PageTree pages, int index) {
  final page = pages[index]?.dict;
  final items = page?['Annots'];
  if (page == null || items is! List<Object?>) return const [];
  final file = pages.file;
  final own = pages.numberOf(index);
  if (items.every((item) => item is PdfRef) || own <= 0) {
    return [for (final item in items.whereType<PdfRef>()) item.number];
  }
  final refs = [
    for (final item in items)
      switch (item) {
        PdfDict() => () {
          final number = file.nextNumber;
          file.change(number, item);
          return PdfRef(number, 0);
        }(),
        _ => item,
      },
  ];
  file.change(own, PdfDict({...page.entries, 'Annots': refs}, file));
  pages.forget(index);
  return [for (final item in refs.whereType<PdfRef>()) item.number];
}

/// Makes [numbers] the annotations of the page at [index].
void setAnnotations(
  DocumentEdits edits,
  PageTree pages,
  int index,
  List<PdfRef> refs,
) {
  final own = pages.numberOf(index);
  if (own <= 0) {
    throw const PdfException(
      PdfError.invalid,
      'The file is too damaged to change this page.',
    );
  }
  edits
    ..update(own, {'Annots': refs})
    ..touch(index);
  pages.forget(index);
}

/// Adds [stream] to the document, and the streams within it as objects of
/// their own, which they have to be in a file.
PdfRef addStream(DocumentEdits edits, PdfStream stream) {
  Object? lifted(Object? value) => switch (value) {
    final PdfStream inner => addStream(edits, inner),
    final PdfDict dict => PdfDict({
      for (final MapEntry(:key, :value) in dict.entries.entries)
        key: lifted(value),
    }, dict.resolver),
    final List<Object?> list => [for (final item in list) lifted(item)],
    _ => value,
  };

  final dict = PdfDict({
    for (final MapEntry(:key, :value) in stream.dict.entries.entries)
      key: lifted(value),
  }, stream.dict.resolver);
  final bytes = stream.rawBytes;
  return edits.add(PdfStream(dict, () => bytes));
}
