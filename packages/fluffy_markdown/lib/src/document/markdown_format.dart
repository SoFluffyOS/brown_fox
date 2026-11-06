import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/document/markdown_document.dart';
import 'package:fluffy_markdown/src/emit/emit.dart';

/// Markdown as a format documents are built from, for hosts that show a
/// document from its text, such as fluffy_render's document views.
final class MarkdownFormat implements DocumentFormat {
  const MarkdownFormat({
    this.gfm = true,
    this.rawHtml = true,
    this.marker,
    this.forEditing = false,
  });

  /// Whether GitHub's extensions are read.
  final bool gfm;

  /// Whether raw HTML makes elements; without, it shows as text.
  final bool rawHtml;

  /// The host's mark, built as its element, or `null`.
  final MarkdownMarker? marker;

  /// Whether documents are built to be edited where they show; see
  /// [MarkdownDocument.forEditing].
  final bool forEditing;

  @override
  DocumentBuilder newBuilder() => MarkdownDocument(
    gfm: gfm,
    rawHtml: rawHtml,
    marker: marker,
    forEditing: forEditing,
  );

  @override
  bool operator ==(Object other) =>
      other is MarkdownFormat &&
      other.gfm == gfm &&
      other.rawHtml == rawHtml &&
      other.marker == marker &&
      other.forEditing == forEditing;

  @override
  int get hashCode => Object.hash(gfm, rawHtml, marker, forEditing);
}
