import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/inline_layout.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/styled_lines.dart';
import 'package:fluffy_render/src/layout/word_face.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

export 'package:fluffy_render/src/layout/styled_lines.dart' show PlainLayout;

/// Breaks paragraphs of plain text into lines in Dart, from the shaped
/// widths of their words, so laying out a long page does not build a native
/// paragraph per block; the painter builds one when the block is drawn.
///
/// A word is shaped once per font, alone, before a space and after one, so
/// kerning and ligatures inside it and against the spaces around it are
/// counted, and a line is as wide as the shaped text the native breaker
/// sees. Text in several fonts, such as a code span or a bold word, is
/// broken by [StyledLines]. Only text whose breaks are certain is answered:
/// Latin-1 that wraps at spaces alone, with no line just off the width by
/// [tolerance] or less either way and no word too long for a line.
/// Everything else gets `null` and a native paragraph.
final class PlainLines {
  PlainLines(this._styles) {
    _styled = StyledLines(_faceFor, _budget);
  }

  final TextStyleBuilder _styles;
  final Map<int, List<WordFace>> _faces = {};
  final WordBudget _budget = WordBudget();
  late final StyledLines _styled;
  var _fontVersion = -1;

  /// Off, every paragraph is shaped natively; tests compare the two.
  bool enabled = true;

  /// Off, only text in the block's own font is answered in Dart.
  bool styledEnabled = true;

  /// How close a line may come to the width before the break is left to a
  /// native paragraph: shaped widths add up to within float rounding.
  static const double tolerance = StyledLines.tolerance;

  /// Words remembered over every font; past it they are forgotten at once.
  static const int wordLimit = 1 << 16;

  /// Paragraphs answered, and refused, since the engine was made.
  int answered = 0;
  int refused = 0;

  /// Paragraphs in several fonts answered, a part of [answered].
  int answeredStyled = 0;

  /// Words shaped to measure them, and the paragraphs that shaped them.
  int get wordsMeasured => _budget.wordsMeasured;
  int get batches => _budget.batches;

  /// On, every answer is checked against a native paragraph and
  /// [mismatches] counts those that differ in lines, height or baseline;
  /// for tests.
  bool verify = false;
  int mismatches = 0;

  /// Told what differed, for each mismatch [verify] finds.
  void Function(String what)? onMismatch;

  /// Script hashes whose answer a native paragraph contradicted.
  final Set<int> _distrusted = {};

  /// The lines of [script] laid out [width] wide, or `null` when only a
  /// native paragraph can tell them.
  PlainLayout? layout(ParagraphScript script, double width) {
    final runs = _runsOf(script);
    if (runs == null) return null;
    final single = _single(script, runs);
    if (single == null && !_tryStyled(script)) return null;
    final result = switch (single) {
      final text? => _layoutPlain(script, text, width),
      null => _styled.layout(script.lineFloor, runs, width),
    };
    if (result == null) {
      refused++;
      if (single == null) _rememberRefusal(script);
      return null;
    }
    answered++;
    if (single == null) answeredStyled++;
    if (verify) _checkLayout(script, width, result);
    return result;
  }

  /// The min-content and max-content widths of [script], rounded up to a
  /// sixty-fourth as a native paragraph's are, or `null` when only a native
  /// paragraph can tell them.
  (double, double)? measure(ParagraphScript script) {
    final runs = _runsOf(script);
    if (runs == null) return null;
    final single = _single(script, runs);
    if (single == null && !_tryStyled(script)) return null;
    final result = switch (single) {
      final text? => _measurePlain(script.blockStyle, text),
      null => _styled.measure(runs),
    };
    if (result == null) {
      refused++;
      if (single == null) _rememberRefusal(script);
      return null;
    }
    answered++;
    if (verify) _checkMeasure(script, result);
    return result;
  }

  /// Paragraphs in several fonts refused for knowing too few of their
  /// words, by script hash, with the number of words known then: they are
  /// refused again at once until more words are learned.
  final Map<int, int> _wordsRefused = {};

  /// Paragraphs in several fonts whose text is not plain, by script hash.
  final Set<int> _textRefused = {};

  bool _tryStyled(ParagraphScript script) {
    if (!styledEnabled) return false;
    final hash = script.shapeHash;
    if (_textRefused.contains(hash)) return false;
    return _wordsRefused[hash] != _budget.wordCount;
  }

  void _rememberRefusal(ParagraphScript script) {
    if (_styled.refusedForText) {
      if (_textRefused.length > 4096) _textRefused.clear();
      _textRefused.add(script.shapeHash);
      return;
    }
    if (!_styled.refusedForWords) return;
    if (_wordsRefused.length > 4096) _wordsRefused.clear();
    _wordsRefused[script.shapeHash] = _budget.wordCount;
  }

  /// The text of [runs] when it is all in the block's own font.
  static String? _single(ParagraphScript script, List<StyledRun> runs) {
    if (runs.length != 1) return null;
    final only = runs.first;
    final style = only.style;
    if (style == null) return null;
    if (!ParagraphScript.shapeAlike(style, script.blockStyle)) return null;
    return only.text;
  }

  /// The runs of [script] when it can be answered in Dart at all.
  List<StyledRun>? _runsOf(ParagraphScript script) {
    if (!enabled || _distrusted.contains(script.shapeHash)) return null;
    if (!_breaksAtSpaces(script.blockStyle)) return null;
    final runs = script.styledRuns;
    if (runs == null || runs.isEmpty || !runs.every(_isPlainRun)) {
      refused++;
      return null;
    }
    final first = runs.first.text;
    if (first.isNotEmpty && first.codeUnitAt(0) == 0x20) {
      refused++;
      return null;
    }
    return runs;
  }

  /// Lines that read from the right order their punctuation and numbers by
  /// the bidirectional rules, which a native paragraph follows.
  static bool _breaksAtSpaces(ComputedStyle style) =>
      style.whiteSpace == Kw.normal &&
      style.letterSpacing == 0 &&
      style.wordSpacing == 0 &&
      style.keywordOf(Prop.direction) != Kw.rtl;

  static bool _isPlainRun(StyledRun run) {
    final style = run.style;
    if (style == null) return true;
    if (style.letterSpacing != 0 || style.wordSpacing != 0) return false;
    final whiteSpace = style.whiteSpace;
    return whiteSpace == Kw.normal || whiteSpace == Kw.nowrap;
  }

  /// Text all in the block's own style stands on lines of the root box
  /// alone.
  PlainLayout? _layoutPlain(ParagraphScript script, String text, double width) {
    if (!_isPlain(text)) return null;
    final face = _faceFor(script.blockStyle);
    final breaks = _breakLines(face, text, width);
    if (breaks == null) return null;
    final lines = breaks.ends;
    final root = script.root;
    final height = root.ascent + root.descent;
    return (
      lines: lines,
      height: height * lines,
      baseline: root.ascent,
      lastBaseline: height * (lines - 1) + root.ascent,
      keepsAbove: breaks.fitted + breaks.fitMargin,
      keepsBelow: breaks.overflowed - tolerance,
    );
  }

  (double, double)? _measurePlain(ComputedStyle block, String text) {
    if (!_isPlain(text) || text.codeUnitAt(text.length - 1) == 0x20) {
      return null;
    }
    final words = _words(text);
    if (words.any(LineBreakRules.mayBreakInside)) return null;
    for (var position = 1; position < words.length; position++) {
      final glued = LineBreakRules.glued(words[position - 1], words[position]);
      if (glued) return null;
    }
    final face = _faceFor(block);
    final indices = face.lookUp(words);
    if (indices == null) return null;
    var widest = 0.0;
    var line = 0.0;
    final last = words.length - 1;
    for (var position = 0; position <= last; position++) {
      final word = indices[position];
      final body = face.body(word, followedBySpace: position < last);
      if (body > widest) widest = body;
      line += body;
      if (position > 0) line += face.lead[word];
    }
    final minimum = LayoutUnit.ceilSum(widest);
    final maximum = LayoutUnit.ceilSum(line);
    if (minimum == null || maximum == null) return null;
    return (minimum, maximum);
  }

  /// Whether a line [extent] wide lies just off [width], where a native sum
  /// rounded differently could break the other way. A line exactly as wide
  /// fits, there as here.
  static bool _tooClose(double extent, double width) {
    final off = (extent - width).abs();
    return off > 0 && off <= tolerance;
  }

  /// Compares a layout with what a native paragraph gives.
  void _checkLayout(ParagraphScript script, double width, PlainLayout dart) {
    final paragraph = InlineLayouter.laid(
      script,
      script.build()..layout(ui.ParagraphConstraints(width: width)),
    );
    final native = (
      lines: paragraph.numberOfLines,
      height: paragraph.height,
      baseline: paragraph.alphabeticBaseline,
      lastBaseline: paragraph.lines.lastBaseline,
    );
    final same =
        native.lines == dart.lines &&
        (native.height - dart.height).abs() < 0.001 &&
        (native.baseline - dart.baseline).abs() < 0.001 &&
        (native.lastBaseline - dart.lastBaseline).abs() < 0.001;
    if (!same) {
      mismatches++;
      onMismatch?.call(
        'layout at $width: dart $dart native $native lines '
        '${[for (final line in paragraph.computeLineMetrics()) '${line.ascent}+${line.descent}@${line.baseline}']} '
        'runs ${[for (final run in script.styledRuns ?? const <StyledRun>[]) '${run.style?.fontSize}/${run.spacer}:"${run.text}"']}',
      );
    }
    paragraph.dispose();
  }

  /// Compares measured widths with what a native paragraph gives.
  void _checkMeasure(ParagraphScript script, (double, double) widths) {
    final paragraph = script.build()
      ..layout(const ui.ParagraphConstraints(width: 1e6));
    final (minimum, maximum) = widths;
    final same =
        _measuredAlike(paragraph.minIntrinsicWidth, minimum) &&
        _measuredAlike(paragraph.maxIntrinsicWidth, maximum);
    if (!same) {
      mismatches++;
      onMismatch?.call(
        'measure: dart $widths native '
        '${paragraph.minIntrinsicWidth} ${paragraph.maxIntrinsicWidth} '
        'runs ${[for (final run in script.styledRuns ?? const <StyledRun>[]) '${run.style?.fontSize}/${run.spacer}:"${run.text}"']}',
      );
    }
    paragraph.dispose();
  }

  /// Whether [dart], a width measured in Dart, is what a native paragraph
  /// measured, [native], rounds up to.
  static bool _measuredAlike(double native, double dart) =>
      LayoutUnit.ceil(native) == dart;

  /// Remembers that [script] did not break as answered, so it is shaped
  /// natively from now on.
  void distrust(ParagraphScript script) {
    if (_distrusted.length > 1024) _distrusted.clear();
    _distrusted.add(script.shapeHash);
  }

  /// Text of printable Latin-1 that starts with a word: no control
  /// characters, soft hyphens or anything the bidi or shaping rules treat
  /// specially.
  static bool _isPlain(String text) {
    if (text.isEmpty || text.codeUnitAt(0) == 0x20) return false;
    return LineBreakRules.isPlain(text);
  }

  /// The greedy breaks the native paragraph makes, or `null` when one is too
  /// close to call.
  LineBreaks<int>? _breakLines(WordFace face, String text, double width) {
    final words = _words(text);
    final indices = face.lookUp(words);
    if (indices == null) return null;
    // A space after the last word still kerns against it.
    final endsWithSpace = text.codeUnitAt(text.length - 1) == 0x20;
    final last = words.length - 1;
    double bodyAt(int position) => face.body(
      indices[position],
      followedBySpace: position < last || endsWithSpace,
    );
    final firstWidth = bodyAt(0);
    var fitMargin = tolerance;
    if (firstWidth > width) return null;
    if (_tooClose(firstWidth, width)) {
      if (last > 0 || !StyledLines.fitsAsOneLine(firstWidth, width)) {
        return null;
      }
      fitMargin = StyledLines.oneLineMargin;
    }
    var line = firstWidth;
    var lines = 1;
    var fitted = firstWidth;
    var overflowed = double.infinity;
    for (var position = 1; position <= last; position++) {
      final body = bodyAt(position);
      final next = line + face.lead[indices[position]] + body;
      if (_tooClose(next, width)) {
        final oneLine =
            lines == 1 &&
            position == last &&
            StyledLines.fitsAsOneLine(next, width);
        if (!oneLine) return null;
        fitMargin = StyledLines.oneLineMargin;
      }
      if (next <= width) {
        line = next;
        if (next > fitted) fitted = next;
        continue;
      }
      // The word moves down whole only if nothing inside it may break, and
      // only if the space before it may break.
      final word = words[position];
      if (LineBreakRules.mayBreakInside(word)) return null;
      if (LineBreakRules.glued(words[position - 1], word)) return null;
      if (body > width || _tooClose(body, width)) return null;
      if (next < overflowed) overflowed = next;
      if (body > fitted) fitted = body;
      line = body;
      lines++;
    }
    return (
      ends: lines,
      fitted: fitted,
      fitMargin: fitMargin,
      overflowed: overflowed,
    );
  }

  /// The words of [text], split at its spaces.
  static List<String> _words(String text) {
    final words = <String>[];
    var start = 0;
    for (var index = 0; index <= text.length; index++) {
      final atEnd = index == text.length;
      if (!atEnd && text.codeUnitAt(index) != 0x20) continue;
      if (index > start) words.add(text.substring(start, index));
      start = index + 1;
    }
    return words;
  }

  WordFace _faceFor(ComputedStyle style) {
    if (_fontVersion != _styles.fonts.version ||
        _budget.wordCount > wordLimit) {
      _faces.clear();
      _wordsRefused.clear();
      _budget.reset();
      _fontVersion = _styles.fonts.version;
    }
    final key = ParagraphScript.measureHashOf(style);
    final bucket = _faces[key] ??= [];
    for (final face in bucket) {
      if (ParagraphScript.measureAlike(face.style, style)) return face;
    }
    final face = WordFace(_styles, _budget, style);
    bucket.add(face);
    return face;
  }
}
