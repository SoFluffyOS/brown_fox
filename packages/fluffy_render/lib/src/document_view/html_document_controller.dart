import 'dart:ui';

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/document_range.dart';
import 'package:fluffy_render/src/document_view/editing/source_editor_handle.dart';
import 'package:fluffy_render/src/document_view/render_html_document.dart';

/// Reads what an `HtmlDocumentView` given it shows, when its host asks:
/// the builder of a document made from another format and what the
/// selection runs through, so the host can map a selection back to that
/// text.
class HtmlDocumentController {
  RenderHtmlDocument? _render;

  /// The builder that made the shown document from its text, such as a
  /// `MarkdownDocument`, or `null` for HTML or before the view is built.
  DocumentBuilder? get builder => _render?.source.builder;

  /// What the selection runs through, or `null` when none of the page's
  /// text is selected.
  DocumentRange? get selection => _render?.selectedRange;

  /// The border box of the view's highlight in the view's coordinates, or
  /// `null` when it outlines nothing.
  Rect? get highlightRect => _render?.highlightRect;

  /// Scrolls what holds the view until its highlight shows, when it does
  /// not already.
  void revealHighlight() => _render?.revealHighlight();

  SourceEditorHandle? _editor;

  /// The selection of an editable view in offsets of its text, or `null`
  /// when it is not editable or no caret is placed.
  SourceSelection? get editSelection => _editor?.selection;

  /// Puts an editable view's selection at [selection] of its text.
  void selectSource(SourceSelection selection) => _editor?.select(selection);

  /// Makes the change [intent] asks for in an editable view's text, as
  /// the person's own edits are made: `false` when it changes nothing.
  bool editSource(SourceIntent intent) => _editor?.edit(intent) ?? false;

  /// Makes [change], worked out by the host, as an edit of the view.
  void applySourceChange(SourceChange change) => _editor?.apply(change);

  /// Gives an editable view the keyboard focus.
  void focusEditor() => _editor?.focus();

  /// The editor of the editable view this controller reads.
  // ignore: use_setters_to_change_properties
  void attachEditor(SourceEditorHandle? editor) => _editor = editor;

  /// The document view this controller reads, from its render object.
  void attach(RenderHtmlDocument render) => _render = render;

  /// Forgets [render] when it is the one read.
  void detach(RenderHtmlDocument render) {
    if (identical(_render, render)) _render = null;
  }
}
