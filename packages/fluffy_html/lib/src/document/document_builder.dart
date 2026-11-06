import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';

/// Builds one document into a [DocumentArena] from text in a format other
/// than HTML, such as Markdown, and builds it again as the text changes,
/// keeping the nodes made from the part of the text that did not.
///
/// A builder holds what updating its document needs, so each document has
/// its own, made by a [DocumentFormat].
abstract interface class DocumentBuilder {
  /// Builds [text] into [arena], which is new or reset.
  HtmlParseResult build(DocumentArena arena, String text);

  /// Readies [arena], built from the text last given, for [text]: returns
  /// the first node to drop, from which [buildTail] builds again, or
  /// [DocumentArena.noNode] when the document must be built whole. The
  /// nodes before it stay as they are, the same elements.
  int prepareUpdate(DocumentArena arena, String text);

  /// Drops the nodes from the one [prepareUpdate] returned on and builds
  /// what follows; returns what the whole document holds.
  HtmlParseResult buildTail(DocumentArena arena);
}

/// A [DocumentBuilder] that shows a change of its text in the nodes it
/// made, when the text builds the same elements: an edit of a word keeps
/// every node, and only the text nodes whose text changed are new to lay
/// out.
abstract interface class PatchingBuilder implements DocumentBuilder {
  /// Makes [arena], built from the text last given, show [text] in place,
  /// when [text] builds the same elements: returns the text nodes whose
  /// text changed, or `null`, changing nothing, when it does not.
  List<int>? patch(DocumentArena arena, String text);
}
