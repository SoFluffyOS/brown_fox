import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// How tall a line of text in one font stands: above and below its
/// baseline.
typedef LineExtent = ({double ascent, double descent});

/// What measuring words costs across every font, shared by the faces that
/// learn them.
final class WordBudget {
  /// Words remembered over every font.
  var wordCount = 0;

  /// Words shaped to learn them, which the free budget counts.
  var shapedCount = 0;

  /// Words shaped to measure them, and the paragraphs that shaped them.
  int wordsMeasured = 0;
  int batches = 0;

  /// Paragraphs in several fonts that measured new words freely.
  var styledLearned = 0;

  void reset() {
    wordCount = 0;
    shapedCount = 0;
    styledLearned = 0;
  }
}

/// One font's word widths and line metrics: the font, size, weight and
/// slant of a style, whatever its colour or decoration.
final class WordFace {
  WordFace(this._styles, this._budget, this.style)
    : _paragraphStyle = _styles.paragraphStyle(style),
      _textStyle = _styles.cachedTextStyle(style, decorated: false);

  final TextStyleBuilder _styles;
  final WordBudget _budget;

  /// The style the face was made for; others that shape alike share it.
  final ComputedStyle style;
  final ui.ParagraphStyle _paragraphStyle;
  final ui.TextStyle _textStyle;

  /// A paragraph of this face alone, in a block of its own style: the
  /// height of one line, what each further line adds, ascent plus descent
  /// of a line, and the first baseline.
  late final ({
    double oneLine,
    double lineStep,
    double lineBox,
    double baseline,
  })
  block = _measureBlock();

  /// The ascent and descent a run of this face gives a line, line height
  /// included, without the block's strut.
  LineExtent get run => (_runProbe ??= _measureRun()).extent;

  /// The advance of a space at the end of a run of this face, with nothing
  /// of the same run after it to kern against.
  double get spaceAdvance => (_runProbe ??= _measureRun()).space;

  ({LineExtent extent, double space})? _runProbe;

  /// The ascent and descent the strut of a block in this style gives every
  /// line, the least a line of it stands.
  late final LineExtent strut = _measureStrut();

  final Map<String, int> _index = {};

  /// Words whose glyphs come partly from a fallback font, which makes their
  /// line taller than the face's own; a paragraph holding one is shaped
  /// natively.
  final Set<String> _unfit = {};

  /// Whether [word] was found to need a fallback font.
  bool unfit(String word) => _unfit.contains(word);

  /// Per word: its width with nothing after it, the kerning of its last
  /// letter against a space that follows, and the width of the space before
  /// it with its kerning against the first letter.
  Float64List bare = Float64List(64);
  Float64List trail = Float64List(64);
  Float64List lead = Float64List(64);

  /// The width word [index] adds to a line, without the space before it.
  double body(int index, {required bool followedBySpace}) =>
      switch (followedBySpace) {
        true => bare[index] + trail[index],
        false => bare[index],
      };

  static const double _unbounded = 1e6;

  ui.Paragraph _shape(String text, double width) {
    final builder = ui.ParagraphBuilder(_paragraphStyle)
      ..pushStyle(_textStyle)
      ..addText(text);
    return builder.build()..layout(ui.ParagraphConstraints(width: width));
  }

  ({double oneLine, double lineStep, double lineBox, double baseline})
  _measureBlock() {
    final one = _shape('x', _unbounded);
    final oneLine = one.height;
    final first = one.getLineMetricsAt(0);
    final baseline = first?.baseline ?? one.alphabeticBaseline;
    final lineBox = switch (first) {
      null => one.height,
      final metrics => metrics.ascent + metrics.descent,
    };
    one.dispose();
    final two = _shape('x x', 1);
    final lineStep = two.height - oneLine;
    two.dispose();
    return (
      oneLine: oneLine,
      lineStep: lineStep,
      lineBox: lineBox,
      baseline: baseline,
    );
  }

  /// One paragraph without a strut: a line of `x` alone, then a space of
  /// this face before an `x` of another size, then that `x` alone, so the
  /// space's advance is the difference of the last two lines.
  ({LineExtent extent, double space}) _measureRun() {
    final other = _styles.textStyle(style, decorated: false, scale: 0.5);
    final builder =
        ui.ParagraphBuilder(_styles.paragraphStyle(style, strut: false))
          ..pushStyle(_textStyle)
          ..addText('x\n ')
          ..pop()
          ..pushStyle(other)
          ..addText('x\nx');
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: _unbounded));
    final lines = paragraph.computeLineMetrics();
    paragraph.dispose();
    _budget.batches += 1;
    if (lines.length < 3) {
      return (extent: (ascent: double.nan, descent: double.nan), space: 0);
    }
    return (
      extent: (ascent: lines[0].ascent, descent: lines[0].descent),
      space: lines[1].width - lines[2].width,
    );
  }

  /// The strut's ascent and descent. A line of the strut alone, forced and
  /// holding text far smaller, tells the descent exactly, as its height
  /// less its baseline, but only its height rounded; the ascent comes from
  /// the font's metrics and must round to that height with the descent.
  LineExtent _measureStrut() {
    const unknown = (ascent: double.nan, descent: double.nan);
    final tiny = _styles.textStyle(style, decorated: false, scale: 0.01);
    final builder =
        ui.ParagraphBuilder(_styles.paragraphStyle(style, forceStrut: true))
          ..pushStyle(tiny)
          ..addText('x');
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: _unbounded));
    final first = paragraph.getLineMetricsAt(0);
    final height = paragraph.height;
    paragraph.dispose();
    _budget.batches += 1;
    if (first == null) return unknown;
    final descent = height - first.baseline;
    final computed = _styles.strutExtent(style);
    final agrees =
        (computed.descent - descent).abs() < 0.01 &&
        lineHeight(computed.ascent + descent) == height;
    if (!agrees) return unknown;
    return (ascent: computed.ascent, descent: descent);
  }

  /// The height a native line of [extent] ascent plus descent is given:
  /// rounded to the nearest pixel, half up.
  static double lineHeight(double extent) => (extent + 0.5).floorToDouble();

  /// The index of [word] when it is known or composed from known
  /// characters, or `null`.
  int? known(String word) => _index[word] ?? _composeNumber(word);

  /// The index of each of [words], shaping those not known yet, or `null`
  /// when too many are new to be worth it.
  List<int>? lookUp(List<String> words) {
    final indices = List<int>.filled(words.length, -1);
    List<String>? missing;
    for (var position = 0; position < words.length; position++) {
      final word = words[position];
      final index = known(word);
      if (index != null) {
        indices[position] = index;
        continue;
      }
      if (unfit(word)) return null;
      (missing ??= []).add(word);
    }
    if (missing == null) return indices;
    if (!WordFace.worthLearning(_budget, words.length, missing.length)) {
      return null;
    }
    learn(missing);
    for (var position = 0; position < words.length; position++) {
      if (indices[position] >= 0) continue;
      final learned = _index[words[position]];
      if (learned == null) return null;
      indices[position] = learned;
    }
    return indices;
  }

  /// Paragraphs shorter than this are answered only when every word is
  /// known; a label of a word or two rarely comes back to repay measuring.
  static const int learningWords = 6;

  /// Words learned freely, over every font, before a paragraph must already
  /// know most of its own: measuring a word shapes it three times, so a
  /// paragraph of mostly new words is cheaper to shape whole unless its
  /// words come back.
  static const int warmWords = 256;

  /// Whether a paragraph of [words] words, [missing] of them unknown, is
  /// worth measuring them for.
  static bool worthLearning(WordBudget budget, int words, int missing) {
    if (missing == 0) return true;
    if (words < learningWords) return false;
    final warm = budget.shapedCount < warmWords;
    return warm || missing * 4 <= words;
  }

  /// The longest paragraph in several fonts, in pieces, that may measure
  /// all its words while the free budget lasts: a short one, a card, a list
  /// item or a table row, often shares them with the next, while a long one
  /// of new words is often left to a native paragraph after all, at a break
  /// too close to call.
  static const int styledWarmPieces = 24;

  /// How many of a paragraph's [words] in several fonts may be new for it to
  /// be worth measuring them.
  static int missingAllowed(WordBudget budget, int words) {
    if (words < learningWords) return 0;
    final warm = budget.shapedCount < warmWords;
    if (!warm || words > styledWarmPieces) return words ~/ 4;
    // The first few learn every word, which short paragraphs that repeat,
    // cards or rows, share from then on; the rest must know half of theirs.
    if (budget.styledLearned < styledFreeParagraphs) return words;
    return words ~/ 2;
  }

  /// Paragraphs in several fonts that may learn all their words.
  static const int styledFreeParagraphs = 4;

  /// Characters a number is written with. Fonts kern them in pairs at most
  /// and never join them, so a number's width adds up from its characters,
  /// and the counters and table cells of a page, each written once, need no
  /// shaping of their own.
  static const String _numberCharacters = '0123456789.,';

  /// Per number character: its advance, the kerning of a space after it,
  /// and the width of a space before it; then the kerning of each pair.
  /// Empty until a number is first composed.
  Float64List _numberAdvances = Float64List(0);
  Float64List _numberPairs = Float64List(0);
  var _numbersTried = false;

  /// The index of [word] composed from its characters when it is a number,
  /// or `null`.
  int? _composeNumber(String word) {
    const count = _numberCharacters.length;
    for (var index = 0; index < word.length; index++) {
      if (!_numberCharacters.contains(word[index])) return null;
    }
    if (_numberAdvances.isEmpty) {
      if (_numbersTried) return null;
      _numbersTried = true;
      if (!_measureNumbers()) return null;
    }
    var bare = 0.0;
    var previous = -1;
    for (var index = 0; index < word.length; index++) {
      final character = _numberCharacters.indexOf(word[index]);
      bare += _numberAdvances[character * 3];
      if (previous >= 0) bare += _numberPairs[previous * count + character];
      previous = character;
    }
    final first = _numberCharacters.indexOf(word[0]);
    return _learn(
      word,
      alone: bare,
      kerned: bare + _numberAdvances[previous * 3 + 1],
      spaced: bare + _numberAdvances[first * 3 + 2],
    );
  }

  /// Shapes every number character alone, before and after a space, and
  /// every pair of them, each on a line of its own. Returns whether the
  /// widths came back.
  bool _measureNumbers() {
    const characters = _numberCharacters;
    final text = StringBuffer();
    for (var index = 0; index < characters.length; index++) {
      final character = characters[index];
      text.write('$character\n$character \n $character\n');
    }
    for (var left = 0; left < characters.length; left++) {
      for (var right = 0; right < characters.length; right++) {
        text.write('${characters[left]}${characters[right]}\n');
      }
    }
    final paragraph = _shape(text.toString(), _unbounded);
    final lines = paragraph.computeLineMetrics();
    paragraph.dispose();
    _budget.batches += 1;
    const count = characters.length;
    if (lines.length < count * 3 + count * count) return false;
    final advances = Float64List(count * 3);
    for (var index = 0; index < count; index++) {
      final alone = lines[index * 3].width;
      advances[index * 3] = alone;
      advances[index * 3 + 1] = lines[index * 3 + 1].width - alone;
      advances[index * 3 + 2] = lines[index * 3 + 2].width - alone;
    }
    final pairs = Float64List(count * count);
    for (var left = 0; left < count; left++) {
      for (var right = 0; right < count; right++) {
        final pair = lines[count * 3 + left * count + right].width;
        pairs[left * count + right] =
            pair - advances[left * 3] - advances[right * 3];
      }
    }
    _numberAdvances = advances;
    _numberPairs = pairs;
    return true;
  }

  /// Keeps the widths of [word] and returns its index.
  int _learn(
    String word, {
    required double alone,
    required double kerned,
    required double spaced,
  }) {
    final index = _index.length;
    if (index == bare.length) {
      bare = Float64List(index * 2)..setRange(0, index, bare);
      trail = Float64List(index * 2)..setRange(0, index, trail);
      lead = Float64List(index * 2)..setRange(0, index, lead);
    }
    bare[index] = alone;
    trail[index] = kerned - alone;
    lead[index] = spaced - alone;
    _index[word] = index;
    _budget.wordCount++;
    return index;
  }

  /// Shapes [words] in one paragraph, each on lines of its own: alone, with
  /// a space after it and with a space before it, and keeps the widths of
  /// those lines.
  void learn(List<String> words) => learnTogether(_budget, {this: words});

  /// The lines of [_measureRun], to be shaped with words.
  void _addRunProbe(ui.ParagraphBuilder builder) {
    builder
      ..addText('x\n ')
      ..pop()
      ..pushStyle(_styles.textStyle(style, decorated: false, scale: 0.5))
      ..addText('x\nx\n')
      ..pop()
      ..pushStyle(_textStyle);
  }

  /// Shapes the [words] of several faces in one paragraph, each word on
  /// lines of its own in its face: alone, with a space after it and with a
  /// space before it, and keeps the widths of those lines. A face that has
  /// not measured its line yet does it there too, so a paragraph in several
  /// fonts learns what it lacks with one native paragraph.
  static void learnTogether(
    WordBudget budget,
    Map<WordFace, List<String>> words,
  ) {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle());
    final plan = <(WordFace, Set<String>, bool)>[];
    var measured = 0;
    for (final MapEntry(key: face, value: list) in words.entries) {
      final fresh = <String>{...list};
      final probe = face._runProbe == null;
      builder.pushStyle(face._textStyle);
      if (probe) face._addRunProbe(builder);
      for (final word in fresh) {
        builder.addText('$word\n$word \n $word\n');
      }
      builder.pop();
      plan.add((face, fresh, probe));
      measured += fresh.length;
    }
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: _unbounded));
    final lines = paragraph.computeLineMetrics();
    paragraph.dispose();
    budget
      ..batches += 1
      ..wordsMeasured += measured
      ..shapedCount += measured;
    var line = 0;
    for (final (face, fresh, probe) in plan) {
      if (probe) {
        if (line + 3 > lines.length) return;
        face._runProbe = (
          extent: (ascent: lines[line].ascent, descent: lines[line].descent),
          space: lines[line + 1].width - lines[line + 2].width,
        );
        line += 3;
      }
      final own = face.run;
      for (final word in fresh) {
        if (line + 3 > lines.length) return;
        final metrics = lines[line];
        final ownFont =
            (metrics.ascent - own.ascent).abs() < 0.001 &&
            (metrics.descent - own.descent).abs() < 0.001;
        if (!ownFont) {
          face._unfit.add(word);
          line += 3;
          continue;
        }
        face._learn(
          word,
          alone: lines[line].width,
          kerned: lines[line + 1].width,
          spaced: lines[line + 2].width,
        );
        line += 3;
      }
    }
  }
}
