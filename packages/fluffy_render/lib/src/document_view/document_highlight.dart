import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document/document.dart';

export 'package:fluffy_html/fluffy_html.dart' show DocumentBuilder;

/// The element an [HtmlDocumentView] outlines, as an inspector outlines it:
/// found again in each document the view makes, so it follows the text it
/// stands for through updates, such as the block at an editor's cursor.
abstract interface class DocumentHighlight {
  /// The element to outline in [document], which [builder] made from the
  /// view's text (`null` for HTML), or `DocumentArena.noNode` for none.
  int nodeIn(FluffyDocument document, DocumentBuilder? builder);
}
