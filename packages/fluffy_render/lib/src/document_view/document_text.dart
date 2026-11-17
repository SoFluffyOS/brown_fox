import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// A paragraph of the laid-out page: its run, where it stands in the
/// document, and its text as the paragraph holds it.
final class TextRun {
  TextRun(this.run, this.origin, this.text);

  final InlineRun run;
  final ui.Offset origin;

  /// The paragraph's text, a space where an inline box or a gap holds none.
  final String text;

  int get length => text.length;

  ui.Rect get bounds =>
      origin & ui.Size(math.max(run.layoutWidth, run.width), run.height);
}

/// The part of a [TextRun] in one piece of text: paragraph offsets
/// [start] to [end].
typedef PieceRun = ({int run, int start, int end});

/// A place in the page's text: a paragraph, by its index in reading order,
/// and an offset in it. A block widget stands before offset 0 of the
/// paragraph after it, as offset -1.
typedef TextPlace = ({int run, int offset});

/// Orders two [TextPlace]s as the page reads.
int compareTextPlaces(TextPlace a, TextPlace b) {
  if (a.run != b.run) return a.run.compareTo(b.run);
  return a.offset.compareTo(b.offset);
}

/// The text of a laid-out page in reading order, cut into pieces at the
/// elements widgets stand in for: piece `i` is the text between the widget
/// `i - 1` and the widget `i`, in the order of their elements.
final class DocumentText {
  DocumentText._(this.runs, this.pieces, this.slotPlaces);

  /// No text, before the first layout.
  DocumentText.empty()
    : runs = const [],
      pieces = const [],
      slotPlaces = const [];

  /// Reads the paragraphs of [document]'s last layout. [slots] are the
  /// elements widgets stand in for, in document order.
  ///
  /// The paragraphs of [prior], the text read before, whose blocks lie
  /// wholly before node [keptBefore] and which layout kept as they were,
  /// in the same place, are taken over as they are: an update to the end
  /// of a long page reads the text of what it changed. With
  /// [changedBlocks], the blocks an update changed the text of in place,
  /// every other paragraph layout kept is taken over.
  ///
  /// With [emptyLines], a paragraph that holds no text nor box, as an empty
  /// one with only a line break does, is read too, as an empty one an
  /// editor puts its caret on, and one of pictures alone, which the caret
  /// stands beside.
  factory DocumentText.read(
    FluffyDocument document,
    List<int> slots, {
    DocumentText? prior,
    int keptBefore = 0,
    Set<int>? changedBlocks,
    bool emptyLines = false,
  }) {
    final engine = document.layout;
    final arena = document.arena;
    final kept = Map<InlineRun, TextRun>.identity();
    if (prior != null && changedBlocks != null) {
      for (final textRun in prior.runs) {
        if (changedBlocks.contains(textRun.run.block)) continue;
        kept[textRun.run] = textRun;
      }
    } else if (prior != null && keptBefore > 0 && arena.isLinear) {
      for (final textRun in prior.runs) {
        final block = textRun.run.block;
        if (block + arena.subtreeSize[block] > keptBefore) continue;
        kept[textRun.run] = textRun;
      }
    }
    final runs = <TextRun>[];
    final pieces = List<List<PieceRun>>.generate(
      slots.length + 1,
      (_) => <PieceRun>[],
    );
    final slotPlaces = List<TextPlace?>.filled(slots.length, null);
    final clientRects = ClientRects(engine);
    for (final block in _blocksInOrder(document)) {
      final blockRuns = engine.store.runs[block];
      if (blockRuns == null) continue;
      final laidOut = engine.borderBoxInDocument(block);
      // Text is drawn where transforms such as `translate` move its box, so
      // the selection and caret are found and drawn there too.
      final drawnAt = clientRects.movedPoint(block, laidOut.topLeft);
      for (final run in blockRuns) {
        final emptyLine =
            emptyLines && (run.atomics.isEmpty || _picturesAlone(arena, run));
        if (run.spans.isEmpty && !emptyLine) continue;
        final index = runs.length;
        final origin = ui.Offset(drawnAt.dx + run.x, drawnAt.dy + run.y);
        runs.add(switch (kept[run]) {
          final same? when same.origin == origin => same,
          _ => TextRun(run, origin, _runText(run)),
        });
        _cut(run, index, slots, pieces, slotPlaces);
      }
    }
    // A widget with no text after it on its line stands before the next
    // paragraph, or past the last.
    for (var slot = 0; slot < slots.length; slot++) {
      if (slotPlaces[slot] != null) continue;
      final next = _firstRunOf(pieces, slot + 1);
      slotPlaces[slot] = (run: next ?? runs.length, offset: -1);
    }
    return DocumentText._(runs, pieces, slotPlaces);
  }

  final List<TextRun> runs;
  final List<List<PieceRun>> pieces;

  /// The first paragraph that is not the one [prior] read in its place.
  int firstChangedRun(DocumentText prior) {
    final shared = math.min(runs.length, prior.runs.length);
    for (var index = 0; index < shared; index++) {
      if (!identical(runs[index], prior.runs[index])) return index;
    }
    return shared;
  }

  /// Where each widget stands in the text.
  final List<TextPlace?> slotPlaces;

  static int? _firstRunOf(List<List<PieceRun>> pieces, int from) {
    for (var index = from; index < pieces.length; index++) {
      if (pieces[index].isNotEmpty) return pieces[index].first.run;
    }
    return null;
  }

  /// Splits [run]'s spans among the pieces by how many widget elements come
  /// before each.
  static void _cut(
    InlineRun run,
    int index,
    List<int> slots,
    List<List<PieceRun>> pieces,
    List<TextPlace?> slotPlaces,
  ) {
    var piece = -1;
    var start = 0;
    var end = 0;
    void close() {
      if (piece < 0 || end <= start) return;
      pieces[piece].add((run: index, start: start, end: end));
    }

    for (final span in run.spans) {
      final at = _before(slots, span.node);
      if (at != piece) {
        close();
        // Widgets on this line between the last span and this one stand
        // where this span starts.
        final offset = switch (piece < 0) {
          true => -1,
          false => span.start,
        };
        for (var slot = math.max(piece, 0); slot < at; slot++) {
          slotPlaces[slot] ??= (run: index, offset: offset);
        }
        piece = at;
        start = span.start;
        end = span.end;
        continue;
      }
      start = math.min(start, span.start);
      end = math.max(end, span.end);
    }
    close();
  }

  /// How many of the sorted [slots] come before [node].
  static int _before(List<int> slots, int node) {
    var low = 0;
    var high = slots.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (slots[middle] < node) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return low;
  }

  static Iterable<int> _blocksInOrder(FluffyDocument document) {
    final arena = document.arena;
    final blocks = document.layout.store.runs.keys.toList();
    if (arena.isLinear && arena.shadow.isEmpty) return blocks..sort();
    final order = <int, int>{};
    var counter = 0;
    final pending = <int>[0];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      order[node] = counter++;
      final children = <int>[];
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        children.add(child);
        child = arena.flatNextSibling(child);
      }
      pending.addAll(children.reversed);
    }
    return blocks..sort((a, b) => (order[a] ?? 0).compareTo(order[b] ?? 0));
  }

  static bool _picturesAlone(DocumentArena arena, InlineRun run) =>
      run.atomics.every((node) => arena.tagAtom[node] == Atoms.img);

  static String _runText(InlineRun run) {
    if (run.spans.isEmpty) return ' ' * run.atomics.length;
    var length = 0;
    for (final span in run.spans) {
      length = math.max(length, span.end);
    }
    final units = List<String>.filled(length, ' ');
    for (final span in run.spans) {
      final text = span.text;
      for (var index = 0; index < text.length; index++) {
        final at = span.start + index;
        if (at < length) units[at] = text[index];
      }
    }
    return units.join();
  }

  /// The text from [from] to [to], paragraphs on lines of their own,
  /// without the characters that only mark where a line may break.
  String textBetween(TextPlace from, TextPlace to) {
    final buffer = StringBuffer();
    for (var index = math.max(from.run, 0); index <= to.run; index++) {
      if (index >= runs.length) break;
      final text = runs[index].text;
      final start = switch (index == from.run) {
        true => from.offset.clamp(0, text.length),
        false => 0,
      };
      final end = switch (index == to.run) {
        true => to.offset.clamp(0, text.length),
        false => text.length,
      };
      if (index > math.max(from.run, 0)) buffer.write('\n');
      if (end > start) _writeText(buffer, runs[index], start, end);
    }
    return buffer.toString().replaceAll(_invisible, '');
  }

  /// Writes [textRun]'s text from [start] to [end], without the room its
  /// inline boxes' edges hold.
  static void _writeText(
    StringBuffer buffer,
    TextRun textRun,
    int start,
    int end,
  ) {
    final text = textRun.text;
    var from = start;
    for (final edge in textRun.run.edges) {
      if (edge < start) continue;
      if (edge >= end) break;
      if (edge > from) buffer.write(text.substring(from, edge));
      from = edge + 1;
    }
    if (end > from) buffer.write(text.substring(from, end));
  }

  static final RegExp _invisible = RegExp('[​⁠­]');

  /// The place in the text nearest the document point [point], or the
  /// place of the block widget whose band holds it: the paragraph under
  /// it, or the nearest one, rows counting before columns.
  TextPlace placeAt(
    ui.Offset point,
    ui.Paragraph Function(InlineRun run) paragraphOf,
    List<ui.Rect?> blockSlotRects,
  ) {
    var best = double.infinity;
    TextPlace? found;
    for (var index = 0; index < runs.length; index++) {
      final distance = _distance(runs[index].bounds, point);
      if (distance >= best) continue;
      best = distance;
      final textRun = runs[index];
      final local = point - textRun.origin;
      final clamped = ui.Offset(
        local.dx,
        local.dy.clamp(0, textRun.run.height),
      );
      final offset = paragraphOf(
        textRun.run,
      ).getPositionForOffset(clamped).offset.clamp(0, textRun.length);
      found = (run: index, offset: offset);
    }
    for (var slot = 0; slot < blockSlotRects.length; slot++) {
      final rect = blockSlotRects[slot];
      final place = slotPlaces[slot];
      if (rect == null || place == null) continue;
      final band = ui.Rect.fromLTRB(
        double.negativeInfinity,
        rect.top,
        double.infinity,
        rect.bottom,
      );
      final distance = _distance(band, point);
      if (distance >= best) continue;
      best = distance;
      found = place;
    }
    return found ?? (run: 0, offset: 0);
  }

  static double _distance(ui.Rect rect, ui.Offset point) {
    final vertical = switch (point.dy) {
      final y when y < rect.top => rect.top - y,
      final y when y >= rect.bottom => y - rect.bottom + 0.5,
      _ => 0.0,
    };
    final horizontal = switch (point.dx) {
      final x when x < rect.left => rect.left - x,
      final x when x > rect.right => x - rect.right,
      _ => 0.0,
    };
    return vertical * 1000 + horizontal;
  }
}
