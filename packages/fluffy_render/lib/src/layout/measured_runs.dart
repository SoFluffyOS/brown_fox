import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/paragraph_pool.dart';

/// What measuring a stretch of inline nodes left behind: its script, its
/// shaped paragraph unless the text was measured in Dart, and the ranges the
/// builder recorded.
final class MeasuredRun {
  MeasuredRun({
    required this.script,
    required this.paragraph,
    required this.spans,
    required this.boxes,
    required this.edges,
    required this.noWrap,
  });

  final ParagraphScript script;

  /// `null` when the text was measured in Dart without shaping it.
  final ui.Paragraph? paragraph;
  final List<InlineSpan> spans;
  final List<InlineBoxRange> boxes;
  final List<int> edges;

  /// Whether the block the text sits in never wraps.
  final bool noWrap;
}

/// Paragraphs shaped to learn min-content and max-content widths, kept for
/// the layout that follows in the same pass. A run with nothing but text has
/// the same paragraph whatever its width, so that layout lays the shaped one
/// out again at its width instead of shaping the text a second time.
///
/// The paragraphs live in the [ParagraphPool], pinned, so no more than its
/// capacity exist whatever the page does; at most [maxPending] are pinned, and
/// the oldest is let go first.
final class MeasuredRuns {
  MeasuredRuns(this._pool);

  final ParagraphPool _pool;
  final Map<int, _Entry> _entries = {};

  /// How many measured paragraphs wait at most: a quarter of the pool stays
  /// free for the paragraphs of finished runs.
  int get maxPending => _pool.capacity * 3 ~/ 4;

  /// Measured paragraphs that a layout took over, for tests and profiling.
  int reused = 0;

  /// Off, every layout shapes its text itself; tests compare the two.
  bool enabled = true;

  /// Pool key of the run starting at node [first]; negative, so it cannot
  /// meet a run id.
  static int _key(int first) => -1 - first;

  /// Keeps [paragraph] for the run of [items] in [block], measured in [pass].
  void keep({
    required int pass,
    required int block,
    required List<int> items,
    required ParagraphScript script,
    required ui.Paragraph? paragraph,
    required List<InlineSpan> spans,
    required List<InlineBoxRange> boxes,
    required List<int> edges,
    required bool noWrap,
  }) {
    if (!enabled) {
      paragraph?.dispose();
      return;
    }
    final first = items.first;
    if (_entries.remove(first) != null) _pool.remove(_key(first));
    _entries[first] = _Entry(
      pass,
      block,
      List<int>.of(items),
      script,
      spans,
      boxes,
      edges,
      noWrap,
      shaped: paragraph != null,
    );
    if (paragraph != null) _pool.put(_key(first), paragraph, pinned: true);
    if (_entries.length > maxPending) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _pool.remove(_key(oldest));
    }
  }

  /// The measured paragraph for exactly [items] of [block] in [pass], handed
  /// over for good, or `null`.
  MeasuredRun? take(int pass, int block, List<int> items) {
    if (items.isEmpty) return null;
    final first = items.first;
    final entry = _entries.remove(first);
    if (entry == null) {
      return null;
    }
    final paragraph = switch (entry.shaped) {
      true => _pool.take(_key(first)),
      false => null,
    };
    if (entry.shaped && paragraph == null) return null;
    final same =
        entry.pass == pass &&
        entry.block == block &&
        _sameItems(entry.items, items);
    if (!same) {
      paragraph?.dispose();
      return null;
    }
    reused++;
    return MeasuredRun(
      script: entry.script,
      paragraph: paragraph,
      spans: entry.spans,
      boxes: entry.boxes,
      edges: entry.edges,
      noWrap: entry.noWrap,
    );
  }

  /// Disposes whatever was measured and not taken.
  void clear() {
    for (final first in _entries.keys) {
      _pool.remove(_key(first));
    }
    _entries.clear();
  }

  static bool _sameItems(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}

final class _Entry {
  _Entry(
    this.pass,
    this.block,
    this.items,
    this.script,
    this.spans,
    this.boxes,
    this.edges,
    this.noWrap, {
    required this.shaped,
  });

  final int pass;
  final int block;
  final List<int> items;
  final ParagraphScript script;
  final List<InlineSpan> spans;
  final List<InlineBoxRange> boxes;
  final List<int> edges;
  final bool noWrap;

  /// Whether a paragraph waits in the pool for this entry.
  final bool shaped;
}
