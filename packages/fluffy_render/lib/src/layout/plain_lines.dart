import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// What breaking a plain paragraph into lines in Dart gave.
typedef PlainLayout = ({int lines, double height, double baseline});

/// Breaks paragraphs of plain text into lines in Dart, from the shaped
/// widths of their words, so laying out a long page does not build a native
/// paragraph per block; the painter builds one when the block is drawn.
///
/// A word is shaped once per font, alone, before a space and after one, so
/// kerning and ligatures inside it and against the spaces around it are
/// counted, and a line is as wide as the shaped text the native breaker
/// sees. Only text
/// whose breaks are certain is answered: Latin-1 that wraps at spaces alone,
/// with no line just off the width by [tolerance] or less either way and no
/// word too long for a line. Everything else gets `null` and a native paragraph.
final class PlainLines {
  PlainLines(this._styles);

  final TextStyleBuilder _styles;
  final Map<int, List<_Face>> _faces = {};
  var _fontVersion = -1;
  var _wordCount = 0;

  /// Words shaped to learn them, which the free budget counts.
  var _shapedCount = 0;

  /// Off, every paragraph is shaped natively; tests compare the two.
  bool enabled = true;

  /// How close a line may come to the width before the break is left to a
  /// native paragraph: shaped widths add up to within float rounding.
  static const double tolerance = 0.05;

  /// Words remembered over every font; past it they are forgotten at once.
  static const int wordLimit = 1 << 16;

  /// Words learned freely, over every font, before a paragraph must already
  /// know most of its own: measuring a word shapes it three times, so a
  /// paragraph of mostly new words is cheaper to shape whole unless its
  /// words come back.
  static const int warmWords = 256;

  /// Paragraphs shorter than this are answered only when every word is
  /// known; a label of a word or two rarely comes back to repay measuring.
  static const int learningWords = 6;

  /// Paragraphs answered, and refused, since the engine was made.
  int answered = 0;
  int refused = 0;

  /// Words shaped to measure them, and the paragraphs that shaped them.
  int wordsMeasured = 0;
  int batches = 0;

  /// On, every answer is checked against a native paragraph and
  /// [mismatches] counts those that differ; for tests.
  bool verify = false;
  int mismatches = 0;

  /// Script hashes whose answer a native paragraph contradicted.
  final Set<int> _distrusted = {};

  /// The lines of [script] laid out [width] wide, or `null` when only a
  /// native paragraph can tell them.
  PlainLayout? layout(ParagraphScript script, double width) {
    final text = _plainText(script);
    if (text == null) return null;
    final face = _faceFor(script.blockStyle);
    final lines = _breakLines(face, text, width);
    if (lines == null) {
      refused++;
      return null;
    }
    answered++;
    final height = switch (_keepsFraction(script.blockStyle)) {
      true => face.lineBox * lines,
      false => face.oneLine + (lines - 1) * face.lineStep,
    };
    if (verify) _check(script, width, lines, null);
    return (lines: lines, height: height, baseline: face.baseline);
  }

  /// The min-content and max-content widths of [script], rounded up as the
  /// inline layout rounds a native paragraph's, or `null` when only a native
  /// paragraph can tell them.
  (double, double)? measure(ParagraphScript script) {
    final text = _plainText(script);
    if (text == null || text.codeUnitAt(text.length - 1) == 0x20) return null;
    final words = _words(text);
    if (words.any(_mayBreakInside)) {
      refused++;
      return null;
    }
    final face = _faceFor(script.blockStyle);
    final indices = face.lookUp(words);
    if (indices == null) {
      refused++;
      return null;
    }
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
    // Rounding up near a whole number could go either way.
    if (_nearWhole(widest) || _nearWhole(line)) return null;
    answered++;
    final result = (widest.ceilToDouble(), line.ceilToDouble());
    if (verify) _check(script, null, 0, result);
    return result;
  }

  /// Whether a line [extent] wide lies just off [width], where a native sum
  /// rounded differently could break the other way. A line exactly as wide
  /// fits, there as here.
  static bool _tooClose(double extent, double width) {
    final off = (extent - width).abs();
    return off > 0 && off <= tolerance;
  }

  /// Whether [value] lies just off a whole number, where a native sum
  /// rounded differently would round up to another one. Advances are exact
  /// binary fractions, so a sum that lands on a whole number lands there in
  /// both.
  static bool _nearWhole(double value) {
    final off = (value - value.roundToDouble()).abs();
    return off > 0 && off < tolerance;
  }

  /// The text of [script] when it can be answered in Dart at all.
  String? _plainText(ParagraphScript script) {
    if (!enabled || _distrusted.contains(script.shapeHash)) return null;
    final block = script.blockStyle;
    if (block.whiteSpace != Kw.normal || block.letterSpacing != 0) return null;
    final text = script.plainText;
    if (text == null || !_isPlain(text)) {
      refused++;
      return null;
    }
    return text;
  }

  /// Compares an answer with what a native paragraph gives.
  void _check(
    ParagraphScript script,
    double? width,
    int lines,
    (double, double)? widths,
  ) {
    final paragraph = script.build()
      ..layout(ui.ParagraphConstraints(width: width ?? 1e6));
    final same = switch (widths) {
      null => paragraph.numberOfLines == lines,
      (final minimum, final maximum) =>
        paragraph.minIntrinsicWidth.ceilToDouble() == minimum &&
            paragraph.maxIntrinsicWidth.ceilToDouble() == maximum,
    };
    paragraph.dispose();
    if (!same) mismatches++;
  }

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
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < 0x20 || unit > 0xFF) return false;
      if (unit >= 0x7F && unit < 0xA0) return false;
      if (unit == 0xAD) return false;
    }
    return true;
  }

  /// Line-height as a number or a length keeps fractional line heights; the
  /// inline layout sums the lines' ascent and descent then.
  static bool _keepsFraction(ComputedStyle style) {
    final kind = style.kindOf(Prop.lineHeight);
    return kind == ValueKind.number || kind == ValueKind.length;
  }

  /// The greedy breaks the native paragraph makes, or `null` when one is too
  /// close to call.
  int? _breakLines(_Face face, String text, double width) {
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
    if (firstWidth > width || _tooClose(firstWidth, width)) return null;
    var line = firstWidth;
    var lines = 1;
    for (var position = 1; position <= last; position++) {
      final body = bodyAt(position);
      final next = line + face.lead[indices[position]] + body;
      if (_tooClose(next, width)) return null;
      if (next <= width) {
        line = next;
        continue;
      }
      // The word moves down whole only if nothing inside it may break.
      if (_mayBreakInside(words[position])) return null;
      if (body > width || _tooClose(body, width)) return null;
      line = body;
      lines++;
    }
    return lines;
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

  /// Whether the line breaking rules allow a break inside [word]: after a
  /// hyphen, slash, question or exclamation mark and the like. Letters,
  /// digits, quotes, brackets and the punctuation that ends a clause hold
  /// together.
  static bool _mayBreakInside(String word) {
    for (var index = 0; index < word.length - 1; index++) {
      final unit = word.codeUnitAt(index);
      final holds =
          (unit >= 0x30 && unit <= 0x39) ||
          (unit >= 0x41 && unit <= 0x5A) ||
          (unit >= 0x61 && unit <= 0x7A) ||
          (unit >= 0xC0 && unit != 0xD7 && unit != 0xF7) ||
          unit == 0x2E ||
          unit == 0x2C ||
          unit == 0x3B ||
          unit == 0x3A ||
          unit == 0x27 ||
          unit == 0x22 ||
          unit == 0x28 ||
          unit == 0x29 ||
          unit == 0x5B ||
          unit == 0x5D;
      if (!holds) return true;
    }
    return false;
  }

  _Face _faceFor(ComputedStyle block) {
    if (_fontVersion != _styles.fonts.version || _wordCount > wordLimit) {
      _faces.clear();
      _wordCount = 0;
      _shapedCount = 0;
      _fontVersion = _styles.fonts.version;
    }
    final key = ParagraphScript.shapeHashOf(block);
    final bucket = _faces[key] ??= [];
    for (final face in bucket) {
      if (ParagraphScript.shapeAlike(face.style, block)) return face;
    }
    final face = _Face(this, block);
    bucket.add(face);
    return face;
  }
}

/// One font's word widths and line metrics.
final class _Face {
  _Face(this._owner, this.style)
    : _paragraphStyle = _owner._styles.paragraphStyle(style),
      _textStyle = _owner._styles.cachedTextStyle(style, decorated: false) {
    final one = _shape('x', _unbounded);
    oneLine = one.height;
    final first = one.getLineMetricsAt(0);
    baseline = first?.baseline ?? one.alphabeticBaseline;
    lineBox = switch (first) {
      null => one.height,
      final metrics => metrics.ascent + metrics.descent,
    };
    one.dispose();
    final two = _shape('x x', 1);
    lineStep = two.height - oneLine;
    two.dispose();
  }

  final PlainLines _owner;

  /// The block style the face was made for; others that shape alike share it.
  final ComputedStyle style;
  final ui.ParagraphStyle _paragraphStyle;
  final ui.TextStyle _textStyle;

  late final double oneLine;
  late final double lineStep;
  late final double lineBox;
  late final double baseline;

  final Map<String, int> _index = {};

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

  /// The index of each of [words], shaping those not known yet, or `null`
  /// when too many are new to be worth it.
  List<int>? lookUp(List<String> words) {
    final indices = List<int>.filled(words.length, -1);
    List<String>? missing;
    for (var position = 0; position < words.length; position++) {
      final word = words[position];
      final known = _index[word] ?? _composeNumber(word);
      if (known != null) {
        indices[position] = known;
        continue;
      }
      (missing ??= []).add(word);
    }
    if (missing == null) return indices;
    if (words.length < PlainLines.learningWords) return null;
    final warm = _owner._shapedCount < PlainLines.warmWords;
    if (!warm && missing.length * 4 > words.length) return null;
    _measure(missing);
    for (var position = 0; position < words.length; position++) {
      if (indices[position] >= 0) continue;
      final learned = _index[words[position]];
      if (learned == null) return null;
      indices[position] = learned;
    }
    return indices;
  }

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
    _owner.batches += 1;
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
    _owner._wordCount++;
    return index;
  }

  /// Shapes [words] in one paragraph, each on lines of its own: alone, with
  /// a space after it and with a space before it, and keeps the widths of
  /// those lines.
  void _measure(List<String> words) {
    final fresh = <String>{...words};
    final text = StringBuffer();
    for (final word in fresh) {
      text
        ..write(word)
        ..write('\n')
        ..write(word)
        ..write(' \n ')
        ..write(word)
        ..write('\n');
    }
    final paragraph = _shape(text.toString(), _unbounded);
    final lines = paragraph.computeLineMetrics();
    paragraph.dispose();
    _owner
      ..batches += 1
      ..wordsMeasured += fresh.length
      .._shapedCount += fresh.length;
    if (lines.length < fresh.length * 3) return;
    var line = 0;
    for (final word in fresh) {
      _learn(
        word,
        alone: lines[line].width,
        kerned: lines[line + 1].width,
        spaced: lines[line + 2].width,
      );
      line += 3;
    }
  }
}
