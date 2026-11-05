import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/document_view/text_piece.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// A place in a document view's document: an offset into the data of a
/// text node, or an element, which stands for the whole element.
typedef DocumentPoint = ({int node, int offset});

/// What a document view's selection runs through, start before end: a host
/// that built the document from another format maps it back to that text,
/// as copying a selection of a Markdown preview as Markdown does.
///
/// An element point starts the range at the element's start or ends it at
/// the element's end: a selection that starts or ends in a widget standing
/// in for an element names that element.
typedef DocumentRange = ({DocumentPoint start, DocumentPoint end});

/// Reads the [DocumentRange] of the selection in [pieces], the page's text
/// between the widgets standing in for the elements [slots], or `null`
/// when none of the text is selected.
DocumentRange? readDocumentRange({
  required FluffyDocument document,
  required DocumentText text,
  required List<TextPiece?> pieces,
  required List<int> slots,
}) {
  TextPiece? first;
  TextPiece? last;
  for (final piece in pieces) {
    if (piece?.range == null) continue;
    first ??= piece;
    last = piece;
  }
  if (first == null || last == null) return null;
  final firstRange = first.range;
  final lastRange = last.range;
  if (firstRange == null || lastRange == null) return null;

  final startsInSlot = first.runsIn && first.index > 0;
  final endsInSlot = last.runsOut && last.index < slots.length;
  final start = switch (startsInSlot) {
    true => (node: slots[first.index - 1], offset: 0),
    false => _pointAt(document, text, firstRange.$1, start: true),
  };
  final end = switch (endsInSlot) {
    true => (node: slots[last.index], offset: 0),
    false => _pointAt(document, text, lastRange.$2, start: false),
  };
  if (start == null || end == null) return null;
  return (start: start, end: end);
}

/// The point [place] stands for: in the text node of the span the
/// paragraph holds there, the first after it for a [start], the last
/// before it for an end; the paragraph's block when no span is.
DocumentPoint? _pointAt(
  FluffyDocument document,
  DocumentText text,
  TextPlace place, {
  required bool start,
}) {
  if (place.run < 0 || place.run >= text.runs.length) return null;
  final run = text.runs[place.run].run;
  final offset = place.offset;
  InlineSpan? found;
  for (final span in run.spans) {
    final fits = switch (start) {
      true => offset < span.end,
      false => offset > span.start,
    };
    if (!fits) continue;
    found = span;
    if (start) break;
  }
  if (found == null) return (node: run.block, offset: 0);

  final arena = document.arena;
  if (arena.isElement(found.node)) return (node: found.node, offset: 0);
  final within = offset.clamp(found.start, found.end);
  final shown = found.shownAt(within);
  final data = PageSelection.dataOffsetIn(
    arena.textOf(found.node),
    shown,
    document.layout.style(found.node).whiteSpace,
  );
  return (node: found.node, offset: data);
}
