import 'dart:typed_data';

import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';

/// The numbers a paragraph's layout gave: the width it was laid out at, its
/// height and the baselines of its first and last lines.
final class RunMetrics {
  const RunMetrics(
    this.layoutWidth,
    this.height,
    this.baseline, {
    required this.lastBaseline,
    this.boxOverflow = 0,
    this.keepsAbove = double.infinity,
    this.keepsBelow = double.negativeInfinity,
    this.plainLines = 0,
    this.boxes,
    this.lineTops,
  });

  final double layoutWidth;
  final double height;
  final double baseline;
  final double lastBaseline;

  /// How far the widest line reaches past [layoutWidth], where a box too
  /// wide for its line overflows it while the paragraph keeps its width.
  final double boxOverflow;

  /// The widths, exclusive, between which the paragraph breaks into the
  /// same lines, when known.
  final double keepsAbove;
  final double keepsBelow;

  /// The lines worked out in Dart, which the paragraph built to draw it is
  /// checked against, or 0 when a native paragraph gave the numbers.
  final int plainLines;

  /// The left and top of each placeholder of a paragraph that holds boxes,
  /// in order, so its boxes are placed without building it.
  final Float64List? boxes;

  /// The top of each line of a paragraph of many boxes, which keeps them.
  final List<double>? lineTops;

  /// These numbers for a paragraph laid out [width] wide, where its lines
  /// break the same.
  RunMetrics at(double width) => RunMetrics(
    width,
    height,
    baseline,
    lastBaseline: lastBaseline,
    keepsAbove: keepsAbove,
    keepsBelow: keepsBelow,
    plainLines: plainLines,
    boxes: boxes,
    lineTops: lineTops,
  );

  /// The double just under [width], so a range that holds above it holds
  /// at [width] itself and nowhere below.
  static double justUnder(double width) {
    if (width <= 0 || !width.isFinite) return width;
    _bits.setFloat64(0, width);
    // The 64-bit pattern less one, in two 32-bit halves: dart2js has no
    // 64-bit integer accessors.
    final low = _bits.getUint32(4);
    if (low == 0) {
      _bits.setUint32(0, _bits.getUint32(0) - 1);
    }
    _bits.setUint32(4, (low - 1) & 0xFFFFFFFF);
    return _bits.getFloat64(0);
  }

  static final ByteData _bits = ByteData(8);
}

/// What shaping a paragraph taught, by script, so a page that says the same
/// thing in the same font many times shapes it once, whatever its colour or
/// decoration (see [ParagraphScript.shapesLike]). Only paragraphs made of
/// text alone are kept (see [ParagraphScript.isRepeatable]).
///
/// A paragraph that fits on one line has the same height and baseline at any
/// width it fits in, so one layout answers for all of them: a box that grows
/// or shrinks a little, as a padding change makes every box on a page do,
/// shapes nothing whose lines did not move.
///
/// Entries live in two generations: when the current one is full it becomes
/// the old one and the one before is dropped, and an old entry that is read
/// again moves back into the current one. A page whose working set is near
/// the bound keeps it instead of losing everything at once. Everything is
/// dropped when the fonts change.
final class ScriptCache {
  ScriptCache(this._fonts);

  final FontResolver _fonts;
  Map<int, List<_Entry>> _current = {};
  Map<int, List<_Entry>> _previous = {};
  var _fontVersion = 0;
  var _count = 0;

  /// Scripts and widths kept in one generation; tests lower it.
  int limit = 16384;

  /// Lookups that found their numbers, for tests and profiling.
  int hits = 0;

  /// Off, every paragraph is shaped; tests compare the two.
  bool enabled = true;

  /// The metrics of [script] laid out at [width], if known.
  RunMetrics? run(ParagraphScript script, double width) {
    final entry = _find(script);
    if (entry == null) return null;
    final known = entry.runAt(width);
    if (known != null) hits++;
    return known;
  }

  /// Keeps what laying [script] out at [width] gave. With [fitsFrom], the
  /// paragraph is one line at any width from there up, with the same height
  /// and baseline.
  void storeRun(
    ParagraphScript script,
    double width,
    RunMetrics metrics, {
    double? fitsFrom,
  }) {
    final entry = _entryFor(script);
    if (entry == null) return;
    if (entry.add(width, metrics)) _count++;
    if (fitsFrom != null && fitsFrom < entry.fitsFrom) {
      entry
        ..fitsFrom = fitsFrom
        ..line = metrics;
    }
  }

  /// Lets go of what is known of [script], whose answer a native paragraph
  /// contradicted.
  void forget(ParagraphScript script) {
    final key = script.shapeHash;
    for (final generation in [_current, _previous]) {
      generation[key]?.removeWhere((entry) => entry.script.shapesLike(script));
    }
  }

  /// Widths remembered for one script besides the one-line answer; a new
  /// one then takes the place of the oldest.
  static const int _widthsPerScript = 6;

  /// Min-content and max-content widths of [script], if known.
  (double, double)? measure(ParagraphScript script) {
    final entry = _find(script);
    if (entry == null || !entry.measured) return null;
    hits++;
    return (entry.minimum, entry.maximum);
  }

  void storeMeasure(ParagraphScript script, double minimum, double maximum) {
    final entry = _entryFor(script);
    if (entry == null) return;
    entry
      ..measured = true
      ..minimum = minimum
      ..maximum = maximum;
  }

  _Entry? _find(ParagraphScript script) {
    if (!enabled) return null;
    if (_fontVersion != _fonts.version) clear();
    final key = script.shapeHash;
    final current = _match(_current[key], script);
    if (current != null) return current;
    final old = _match(_previous[key], script);
    if (old == null) return null;
    _previous[key]?.remove(old);
    _adopt(key, old);
    return old;
  }

  _Entry? _entryFor(ParagraphScript script) {
    if (!enabled) return null;
    final found = _find(script);
    if (found != null) return found;
    final created = _Entry(script);
    _adopt(script.shapeHash, created);
    return created;
  }

  void _adopt(int key, _Entry entry) {
    if (_count >= limit) {
      _previous = _current;
      _current = {};
      _count = 0;
    }
    (_current[key] ??= []).add(entry);
    _count += 1 + entry.widths.length;
  }

  static _Entry? _match(List<_Entry>? bucket, ParagraphScript script) {
    if (bucket == null) return null;
    for (final entry in bucket) {
      if (entry.script.shapesLike(script)) return entry;
    }
    return null;
  }

  void clear() {
    _current = {};
    _previous = {};
    _count = 0;
    _fontVersion = _fonts.version;
  }
}

final class _Entry {
  _Entry(this.script);

  final ParagraphScript script;
  final List<double> widths = [];
  final List<RunMetrics> runs = [];

  /// The narrowest width the paragraph is known to fit on one line at.
  double fitsFrom = double.infinity;
  RunMetrics? line;

  var measured = false;
  var minimum = 0.0;
  var maximum = 0.0;

  var _oldest = 0;

  /// Keeps [metrics] for [width]; whether that took room of its own rather
  /// than the place of the oldest width.
  bool add(double width, RunMetrics metrics) {
    if (widths.length < ScriptCache._widthsPerScript) {
      widths.add(width);
      runs.add(metrics);
      return true;
    }
    widths[_oldest] = width;
    runs[_oldest] = metrics;
    _oldest = (_oldest + 1) % widths.length;
    return false;
  }

  RunMetrics? runAt(double width) {
    for (var index = 0; index < widths.length; index++) {
      if (widths[index] == width) return runs[index];
    }
    // Lines that break the same at this width give the same numbers.
    for (final known in runs) {
      if (width > known.keepsAbove && width < known.keepsBelow) {
        return known.at(width);
      }
    }
    final single = line;
    if (single == null || width < fitsFrom) return null;
    return RunMetrics(
      width,
      single.height,
      single.baseline,
      lastBaseline: single.lastBaseline,
      keepsAbove: RunMetrics.justUnder(fitsFrom),
      keepsBelow: double.infinity,
    );
  }
}
