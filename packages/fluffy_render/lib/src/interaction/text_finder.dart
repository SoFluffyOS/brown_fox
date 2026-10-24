import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// One occurrence of a search: the rectangles its text covers, in page
/// coordinates (one per line it spans).
final class FindMatch {
  const FindMatch(this.rects);

  final List<ui.Rect> rects;

  ui.Rect get bounds => rects.reduce((a, b) => a.expandToInclude(b));
}

/// Looks for text in a laid-out document, the way a browser's find bar does:
/// case-insensitive, over the text as shown, one block of text at a time.
final class TextFinder {
  const TextFinder(this.document);

  final FluffyDocument document;

  /// What stands in for the paragraph characters no span holds: the space
  /// the builder emits between inline elements, or an inline box. Reading
  /// them as a space lets "one two" match across `one <b>two</b>`.
  static const _gap = ' ';

  /// Characters that only mark where a line may break.
  static bool _isInvisible(int unit) =>
      unit == 0x200B || unit == 0x2060 || unit == 0x00AD;

  /// Every match of [query] in reading order, at most [limit]. Call after
  /// the document was laid out.
  List<FindMatch> find(String query, {int limit = 2000}) {
    final needle = query.toLowerCase();
    if (needle.trim().isEmpty) return const [];
    final engine = document.layout;
    final found = <FindMatch>[];
    for (final MapEntry(key: block, value: runs) in engine.store.runs.entries) {
      if (!_isShown(block)) continue;
      final origin = engine.borderBoxInDocument(block);
      for (final run in runs) {
        _searchRun(
          run,
          needle,
          origin.left + run.x,
          origin.top + run.y,
          found,
        );
        if (found.length >= limit) break;
      }
      if (found.length >= limit) break;
    }
    found.sort((a, b) {
      final first = a.rects.first;
      final second = b.rects.first;
      final byLine = first.top.compareTo(second.top);
      if (byLine != 0) return byLine;
      return first.left.compareTo(second.left);
    });
    return found;
  }

  bool _isShown(int block) {
    final arena = document.arena;
    var cursor = block;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (document.layout.style(cursor).isDisplayNone) return false;
      cursor = arena.flatParent(cursor);
    }
    return true;
  }

  void _searchRun(
    InlineRun run,
    String needle,
    double left,
    double top,
    List<FindMatch> found,
  ) {
    if (run.spans.every((span) => span.text.isEmpty)) return;
    final length = run.spans.fold<int>(
      0,
      (end, s) => s.end > end ? s.end : end,
    );
    final text = List<String>.filled(length, _gap);
    for (final span in run.spans) {
      for (var index = 0; index < span.text.length; index++) {
        text[span.start + index] = span.text[index];
      }
    }
    // Search without the break hints, remembering where each letter was.
    final readable = StringBuffer();
    final offsets = <int>[];
    for (var index = 0; index < length; index++) {
      if (_isInvisible(text[index].codeUnitAt(0))) continue;
      // A letter that lower-cases to several keeps its own form, so one
      // letter always stays one position.
      final lower = text[index].toLowerCase();
      readable.write(switch (lower.length) {
        1 => lower,
        _ => text[index],
      });
      offsets.add(index);
    }
    final haystack = readable.toString();
    var from = 0;
    ui.Paragraph? paragraph;
    while (true) {
      final at = haystack.indexOf(needle, from);
      if (at < 0) return;
      from = at + needle.length;
      final start = offsets[at];
      final end = offsets[at + needle.length - 1] + 1;
      final shown = paragraph ??= document.layout.inline.paragraphFor(run);
      final rects = <ui.Rect>[
        for (final box in shown.getBoxesForRange(start, end))
          box.toRect().shift(ui.Offset(left, top)),
      ];
      if (rects.isNotEmpty) found.add(FindMatch(rects));
    }
  }
}
