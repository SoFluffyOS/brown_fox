import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// A stretch of a paragraph's text a screen reader reads as one: plain
/// text, or a link's text with where it goes.
typedef OutlinePart = ({String text, String? href, ui.Rect rect});

/// One thing on the page a screen reader stops at, in the frame of the
/// document.
sealed class OutlineEntry {
  const OutlineEntry(this.rect);

  final ui.Rect rect;
}

/// A paragraph: its text in [parts], cut where links start and end, and its
/// heading level, 0 when it is not a heading.
final class OutlineParagraph extends OutlineEntry {
  const OutlineParagraph(super.rect, this.parts, this.headingLevel);

  final List<OutlinePart> parts;
  final int headingLevel;
}

/// A picture the page draws, read out as its alt text.
final class OutlineImage extends OutlineEntry {
  const OutlineImage(super.rect, this.alt);

  final String alt;
}

/// A widget standing in for an element: [slot] is its index among the
/// page's widgets in document order, [text] what its element holds, read
/// out while the widget's own semantics are not built.
final class OutlineSlot extends OutlineEntry {
  const OutlineSlot(super.rect, this.slot, this.text);

  final int slot;
  final String text;
}

/// What a screen reader reads on a laid-out page, in reading order: the
/// paragraphs, the pictures with alt text and the widgets between them.
final class DocumentOutline {
  const DocumentOutline(this.entries, [this._byRun = const {}]);

  /// The outline of [document]'s last layout. [slots] are the elements
  /// widgets stand in for, in document order, and [slotRects] where each
  /// is shown, `null` for one not shown.
  ///
  /// [text] is the page's text when it was read already, with its empty
  /// lines; the entries of [prior]'s paragraphs that layout kept, in the
  /// same place with the same text, are taken over, so an edit reads the
  /// paragraphs it changed.
  factory DocumentOutline.read(
    FluffyDocument document,
    List<int> slots,
    List<ui.Rect?> slotRects, {
    DocumentText? text,
    DocumentOutline? prior,
  }) {
    final arena = document.arena;
    final read = text ?? DocumentText.read(document, slots, emptyLines: true);
    final rects = ClientRects(document.layout);
    final slotSet = slots.toSet();
    final before = <int, List<int>>{};
    final after = <int, List<int>>{};
    for (var slot = 0; slot < slots.length; slot++) {
      if (slotRects[slot] == null) continue;
      final place =
          read.slotPlaces[slot] ?? (run: read.runs.length, offset: -1);
      final into = switch (place.offset < 0) {
        true => before,
        false => after,
      };
      (into[place.run] ??= []).add(slot);
    }
    final entries = <OutlineEntry>[];
    void addSlots(List<int>? among) {
      for (final slot in among ?? const <int>[]) {
        final rect = slotRects[slot];
        if (rect == null) continue;
        final node = slots[slot];
        entries.add(OutlineSlot(rect, slot, _slotText(arena, node)));
      }
    }

    final byRun = Map<InlineRun, _RunEntries>.identity();
    final priorByRun = prior?._byRun ?? const {};
    for (var index = 0; index < read.runs.length; index++) {
      addSlots(before[index]);
      final textRun = read.runs[index];
      final kept = switch (priorByRun[textRun.run]) {
        final same?
            when same.bounds == textRun.bounds && same.text == textRun.text =>
          same,
        _ => null,
      };
      final runEntries =
          kept ??
          _RunEntries(
            textRun.bounds,
            textRun.text,
            _runEntries(document, rects, read, index, slotSet),
          );
      byRun[textRun.run] = runEntries;
      entries.addAll(runEntries.entries);
      addSlots(after[index]);
    }
    addSlots(before[read.runs.length]);
    return DocumentOutline(entries, byRun);
  }

  /// The entries of paragraph [index]: its text and its pictures.
  static List<OutlineEntry> _runEntries(
    FluffyDocument document,
    ClientRects rects,
    DocumentText text,
    int index,
    Set<int> slotSet,
  ) {
    final arena = document.arena;
    final textRun = text.runs[index];
    final entries = <OutlineEntry>[];
    final parts = _parts(document, rects, text, index);
    if (parts.isNotEmpty) {
      entries.add(
        OutlineParagraph(
          textRun.bounds,
          parts,
          _headingLevel(arena, textRun.run.block),
        ),
      );
    }
    for (final node in textRun.run.atomics) {
      if (arena.tagAtom[node] != Atoms.img || slotSet.contains(node)) {
        continue;
      }
      final alt = (arena.attribute(node, arena.atoms.intern('alt')) ?? '')
          .trim();
      if (alt.isEmpty) continue;
      final boxes = rects.of(node);
      entries.add(
        OutlineImage(switch (boxes.isEmpty) {
          true => textRun.bounds,
          false => boxes.reduce((a, b) => a.expandToInclude(b)),
        }, alt),
      );
    }
    return entries;
  }

  /// No outline: a page not laid out yet.
  static const empty = DocumentOutline([]);

  final List<OutlineEntry> entries;

  /// The entries read from each paragraph, for the next read to take over.
  final Map<InlineRun, _RunEntries> _byRun;

  /// An outline of plain lines of text, each over [rect], for a page whose
  /// document was let go of before anything asked for its outline.
  factory DocumentOutline.lines(String text, ui.Rect rect) => DocumentOutline([
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty)
        OutlineParagraph(rect, [(text: line, href: null, rect: rect)], 0),
  ]);

  static String _slotText(DocumentArena arena, int node) {
    final label =
        arena.attribute(node, arena.atoms.intern('aria-label')) ??
        arena.attribute(node, arena.atoms.intern('alt')) ??
        arena.textContent(node);
    return label.trim();
  }

  static int _headingLevel(DocumentArena arena, int block) {
    final tag = arena.tagAtom[block];
    final isHeading = tag >= Atoms.h1 && tag <= Atoms.h6;
    if (!isHeading) return 0;
    return tag - Atoms.h1 + 1;
  }

  /// The text of paragraph [index], cut where links start and end.
  static List<OutlinePart> _parts(
    FluffyDocument document,
    ClientRects rects,
    DocumentText text,
    int index,
  ) {
    final textRun = text.runs[index];
    final run = textRun.run;
    final arena = document.arena;
    final parts = <OutlinePart>[];
    var start = 0;
    var link = DocumentArena.noNode;
    void close(int end) {
      final words = text
          .textBetween((run: index, offset: start), (run: index, offset: end))
          .trim();
      if (words.isEmpty) return;
      final href = switch (link == DocumentArena.noNode) {
        true => null,
        false => arena.attribute(link, Atoms.hrefAttr),
      };
      final boxes = switch (href) {
        null => const <ui.Rect>[],
        _ => rects.of(link),
      };
      parts.add((
        text: words,
        href: href,
        rect: switch (boxes.isEmpty) {
          true => textRun.bounds,
          false => boxes.reduce((a, b) => a.expandToInclude(b)),
        },
      ));
    }

    for (final span in run.spans) {
      final spanLink = _linkAround(arena, span.node, run.block);
      if (spanLink == link) continue;
      close(span.start);
      start = span.start;
      link = spanLink;
    }
    close(textRun.length);
    return parts;
  }

  /// The link [node] is in, up to [block], or [DocumentArena.noNode].
  static int _linkAround(DocumentArena arena, int node, int block) {
    var cursor = node;
    while (cursor > 0 && cursor != block) {
      final isLink =
          arena.isElement(cursor) &&
          arena.tagAtom[cursor] == Atoms.a &&
          arena.hasAttribute(cursor, Atoms.hrefAttr);
      if (isLink) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }
}

/// The entries read from a paragraph over [bounds] with [text].
final class _RunEntries {
  const _RunEntries(this.bounds, this.text, this.entries);

  final ui.Rect bounds;
  final String text;
  final List<OutlineEntry> entries;
}
