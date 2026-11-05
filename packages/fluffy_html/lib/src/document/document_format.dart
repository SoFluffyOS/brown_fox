import 'package:fluffy_html/src/document/document_builder.dart';

/// A text format documents are built from: makes the builder of each.
abstract interface class DocumentFormat {
  DocumentBuilder newBuilder();
}
