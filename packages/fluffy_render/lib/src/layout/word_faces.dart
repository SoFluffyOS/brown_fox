import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/word_face.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// The words measured in each font, for every document laid out with the
/// same text styles: a word's widths depend on its font, size, weight,
/// slant and the device scale alone, which those text styles fix, so the
/// replies of a chat, documents over one [TextStyleBuilder], measure each
/// word once rather than once a reply. A document with text styles of its
/// own measures its own words.
final class WordFaces {
  WordFaces._(this._styles);

  /// The words measured for the documents laid out with [styles].
  static WordFaces of(TextStyleBuilder styles) =>
      _byStyles[styles] ??= WordFaces._(styles);

  static final Expando<WordFaces> _byStyles = Expando();

  final TextStyleBuilder _styles;
  final Map<int, List<WordFace>> _faces = {};

  /// What measuring has cost, over every font.
  final WordBudget budget = WordBudget();

  /// Paragraphs in several fonts refused for knowing too few of their
  /// words, by script hash, with the number of words known then.
  final Map<int, int> wordsRefused = {};

  var _fontVersion = -1;

  /// The face [style] measures its words in, made when none of its kind
  /// is. Every face is forgotten when the fonts change or too many words
  /// are kept.
  WordFace faceFor(ComputedStyle style, {required int wordLimit}) {
    if (_fontVersion != _styles.fonts.version || budget.wordCount > wordLimit) {
      _faces.clear();
      wordsRefused.clear();
      budget.reset();
      _fontVersion = _styles.fonts.version;
    }
    final key = ParagraphScript.measureHashOf(style);
    final bucket = _faces[key] ??= [];
    for (final face in bucket) {
      if (ParagraphScript.measureAlike(face.style, style)) return face;
    }
    final face = WordFace(_styles, budget, style);
    bucket.add(face);
    return face;
  }
}
