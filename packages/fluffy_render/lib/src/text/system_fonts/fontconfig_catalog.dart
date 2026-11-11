import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_render/src/text/system_fonts/codepoint_coverage.dart';
import 'package:fluffy_render/src/text/system_fonts/font_catalog.dart';
import 'package:fluffy_render/src/text/system_fonts/font_name_rules.dart';
import 'package:fluffy_render/src/text/system_fonts/fontconfig_snapshot.dart';
import 'package:fluffy_render/src/text/system_fonts/system_font_face.dart';

/// Learns what fontconfig says about text in a language: the fallback order
/// and the patterns Chrome matches generic families with for it.
typedef FontconfigLearner =
    Future<FontconfigSnapshot?> Function(String lang, List<String> patterns);

/// The fonts of a Linux system as Chrome finds them through fontconfig.
///
/// A name matches an installed family by any of its names, or a missing font
/// by one of its metric class (Arial by Liberation Sans). Generic families
/// resolve through the fonts Chrome's settings name (Times New Roman, Arial,
/// Monospace) and, for Chinese, Japanese and Korean text, through the font
/// fontconfig picks for an ideograph. A character no font of the text has
/// is drawn by the first face in fontconfig's sorted list for the text's
/// language that has it, emoji by the first in the list for emoji.
final class FontconfigCatalog implements FontCatalog {
  FontconfigCatalog(
    FontconfigSnapshot snapshot, {
    this.defaultLang = 'en-us',
    FontconfigLearner? learn,
  }) : _snapshot = snapshot,
       _learn = learn {
    _readFaces(snapshot.faces);
  }

  /// The language of text that names none, the browser's own.
  final String defaultLang;

  /// The language fontconfig sorts color emoji first for.
  static const String emojiLang = 'und-zsye';

  final FontconfigSnapshot _snapshot;
  final FontconfigLearner? _learn;
  final List<SystemFontFace> _faces = [];
  final Map<String, int> _byKey = {};
  final Map<String, List<int>> _byName = {};
  final Map<String, Int32List> _orders = {};
  final Map<String, Int32List> _ranks = {};
  final Map<String, Map<int, int>> _fallbacks = {};
  final Map<String, String?> _matched = {};
  final Set<String> _learning = {};
  final List<void Function()> _listeners = [];

  @override
  bool get loadsFiles => true;

  /// Every face, in the order fontconfig listed them.
  List<SystemFontFace> get faces => _faces;

  void _readFaces(String text) {
    for (final line in text.split('\n')) {
      final fields = line.split('\t');
      if (fields.length < 6) continue;
      final index = int.tryParse(fields[1]);
      if (index == null) continue;
      // Named instances of a variable font are the same face at other axis
      // values; the text engine sets those values itself.
      if (index >= 0x10000) continue;
      final key = _keyOf(fields[0], index);
      if (_byKey.containsKey(key)) continue;
      final families = [
        for (final name in fields[2].split(','))
          if (name.trim().isNotEmpty) name.trim(),
      ];
      if (families.isEmpty) continue;
      final weight = int.tryParse(fields[3]) ?? _regularWeight;
      final face = SystemFontFace(
        path: fields[0],
        index: index,
        families: families,
        coverage: CodepointCoverage(fields[5]),
        bold: weight >= _semiBoldWeight,
        italic: (int.tryParse(fields[4]) ?? 0) > 0,
        weight: cssWeightOf(weight),
      );
      final id = _faces.length;
      _faces.add(face);
      _byKey[key] = id;
      for (final name in families) {
        _byName.putIfAbsent(name.toLowerCase(), () => []).add(id);
      }
    }
  }

  /// The CSS weight of fontconfig's [weight], as fontconfig maps its scale
  /// to OpenType's: 80 is 400, 200 is 700, 210 is 900, between them along
  /// the lines through its named weights.
  static double cssWeightOf(int weight) {
    const points = [
      (0, 100.0),
      (40, 200.0),
      (50, 300.0),
      (75, 380.0),
      (80, 400.0),
      (100, 500.0),
      (180, 600.0),
      (200, 700.0),
      (205, 800.0),
      (210, 900.0),
      (215, 950.0),
    ];
    if (weight <= points.first.$1) return points.first.$2;
    for (var index = 1; index < points.length; index++) {
      final (high, highCss) = points[index];
      if (weight > high) continue;
      final (low, lowCss) = points[index - 1];
      return lowCss + (highCss - lowCss) * (weight - low) / (high - low);
    }
    return points.last.$2;
  }

  static const int _regularWeight = 80;
  static const int _semiBoldWeight = 180;

  static String _keyOf(String path, int index) => '$path#${index & 0xFFFF}';

  @override
  String? familyFor(String name) {
    final lower = name.toLowerCase();
    if (_byName[lower] case final ids?) return _faces[ids.first].family;
    final equivalence = FontNameRules.equivalenceOf(lower);
    if (equivalence == null) return null;
    // Skia's fontconfig port takes fontconfig's own match for the name and
    // keeps it only when it is of the name's class: "MS Gothic" matched to
    // the proportional Noto Sans CJK JP is dropped, whatever monospace
    // Gothic is installed. Without fontconfig's answer, a font of the
    // class stands in.
    final answer = _snapshot.matches[FontconfigSnapshot.namePattern(lower)];
    if (answer != null) return _substituteFrom(answer, equivalence);
    for (final other in FontNameRules.namesOf(equivalence)) {
      if (_byName[other] case final ids?) return _faces[ids.first].family;
    }
    return null;
  }

  @override
  String? genericFamily(String generic, String lang) {
    final example = _ideographOf(lang);
    String? byIdeograph(String family) => switch (example) {
      null => null,
      final ideograph => _match(
        '$family:lang=$lang:charset=${ideograph.toRadixString(16)}',
        lang,
      ),
    };
    return switch (generic) {
      'serif' => byIdeograph('serif') ?? familyFor('times new roman'),
      'sans-serif' => byIdeograph('sans-serif') ?? familyFor('arial'),
      'standard' =>
        byIdeograph('') ?? familyFor('times new roman') ?? _match('sans', lang),
      'monospace' => _match('monospace', lang),
      'system-ui' => _match('sans', lang),
      'emoji' => _match('emoji', lang),
      'cursive' => familyFor('comic sans ms'),
      'fantasy' => familyFor('impact'),
      _ => null,
    };
  }

  /// The character Chrome asks fontconfig about to find the font for the
  /// generic families of Chinese, Japanese or Korean text.
  static int? _ideographOf(String lang) {
    final language = lang.split('-').first;
    return switch (language) {
      'ja' || 'zh' => 0x4E00,
      'ko' => 0xAC00,
      _ => null,
    };
  }

  /// The patterns [genericFamily] matches for text in [lang].
  static List<String> patternsFor(String lang) => [
    if (_ideographOf(lang) case final ideograph?)
      for (final family in const ['serif', 'sans-serif', ''])
        '$family:lang=$lang:charset=${ideograph.toRadixString(16)}',
  ];

  /// The patterns every language matches.
  static const List<String> commonPatterns = ['monospace', 'sans', 'emoji'];

  String? _match(String pattern, String lang) {
    if (_matched.containsKey(pattern)) return _matched[pattern];
    final answer = _snapshot.matches[pattern];
    if (answer == null) {
      prepare(lang);
      return null;
    }
    final id = _firstFace(answer);
    final family = switch (id) {
      null => null,
      _ => _faces[id].family,
    };
    return _matched[pattern] = family;
  }

  /// The family of the face fontconfig answered with [answer] when one of
  /// its names is of [equivalence], else `null`.
  String? _substituteFrom(String answer, int equivalence) {
    final id = _firstFace(answer);
    if (id == null) return null;
    final face = _faces[id];
    for (final family in face.families) {
      final kind = FontNameRules.equivalenceOf(family.toLowerCase());
      if (kind == equivalence) return face.family;
    }
    return null;
  }

  /// The `fc-match` patterns ([FontconfigSnapshot.namePattern]) of the
  /// names of a metric class that [faces], what `fc-list` printed, lack
  /// while it has another name of their class: those a page may name and
  /// fontconfig's answer decides.
  static List<String> substitutionPatterns(String faces) {
    final installed = <String>{};
    for (final line in faces.split('\n')) {
      final fields = line.split('\t');
      if (fields.length < 3) continue;
      for (final name in fields[2].split(',')) {
        final lower = name.trim().toLowerCase();
        if (lower.isNotEmpty) installed.add(lower);
      }
    }
    final covered = <int>{
      for (final name in installed) ?FontNameRules.equivalenceOf(name),
    };
    return [
      for (final name in FontNameRules.names)
        if (!installed.contains(name) &&
            covered.contains(FontNameRules.equivalenceOf(name)))
          FontconfigSnapshot.namePattern(name),
    ];
  }

  int? _firstFace(String answer) {
    for (final line in answer.split('\n')) {
      if (_faceOfLine(line) case final id?) return id;
    }
    return null;
  }

  int? _faceOfLine(String line) {
    final tab = line.indexOf('\t');
    if (tab < 0) return null;
    final index = int.tryParse(line.substring(tab + 1).trim());
    if (index == null) return null;
    return _byKey[_keyOf(line.substring(0, tab), index)];
  }

  @override
  List<SystemFontFace> facesOf(String family) => [
    for (final id in _byName[family.toLowerCase()] ?? const <int>[])
      if (_faces[id].family.toLowerCase() == family.toLowerCase()) _faces[id],
  ];

  @override
  SystemFontFace? fallbackFor(int codePoint, String lang) {
    final order = _orderFor(lang);
    if (order == null) return null;
    final known = _fallbacks.putIfAbsent(order.$1, () => {});
    final cached = known[codePoint];
    if (cached != null) {
      return switch (cached) {
        < 0 => null,
        _ => _faces[cached],
      };
    }
    // Fontconfig matches a character of Chinese or Japanese text, as Chrome
    // asks it for one, with a face that draws ideographs before the faces
    // of other scripts that carry its punctuation, as narrow as theirs.
    final ideographic = _isIdeographic(codePoint);
    var found = -1;
    var other = -1;
    for (final id in order.$2) {
      final coverage = _faces[id].coverage;
      if (!coverage.contains(codePoint)) continue;
      if (ideographic && !coverage.contains(_ideograph)) {
        if (other < 0) other = id;
        continue;
      }
      found = id;
      break;
    }
    if (found < 0) found = other;
    known[codePoint] = found;
    return switch (found) {
      < 0 => null,
      _ => _faces[found],
    };
  }

  @override
  SystemFontFace? firstFaceFor(int codePoint, String lang) {
    final order = _orderFor(lang);
    if (order == null) return null;
    final known = _firsts.putIfAbsent(order.$1, () => {});
    final found = known[codePoint] ??= _firstIn(order.$2, codePoint);
    return switch (found) {
      < 0 => null,
      _ => _faces[found],
    };
  }

  int _firstIn(Int32List order, int codePoint) {
    for (final id in order) {
      if (_faces[id].coverage.contains(codePoint)) return id;
    }
    return -1;
  }

  final Map<String, Map<int, int>> _firsts = {};

  /// [ranks] made twice as far apart, with each face that carries the
  /// punctuation of Chinese and Japanese text but no ideograph moved just
  /// after the first face that draws ideographs: the text engine takes a
  /// character's face from the fallbacks in this order, and Chrome draws
  /// such punctuation in the face of the text around it.
  Int32List _punctuationAfterIdeographs(Int32List ranks) {
    var first = -1;
    for (var id = 0; id < ranks.length; id++) {
      final draws = _faces[id].coverage.contains(_ideograph);
      if (draws && (first < 0 || ranks[id] < ranks[first])) first = id;
    }
    for (var id = 0; id < ranks.length; id++) {
      ranks[id] *= 2;
    }
    if (first < 0) return ranks;
    final after = ranks[first] + 1;
    for (var id = 0; id < ranks.length; id++) {
      final coverage = _faces[id].coverage;
      final punctuationOnly =
          coverage.contains(_fullStop) && !coverage.contains(_ideograph);
      if (punctuationOnly && ranks[id] < after) ranks[id] = after;
    }
    return ranks;
  }

  static const int _fullStop = 0x3002;

  /// The ideograph a face that draws Chinese and Japanese text has.
  static const int _ideograph = 0x4E00;

  /// Whether [codePoint] is a character of Chinese or Japanese text: CJK
  /// punctuation and symbols, kana, ideographs and the fullwidth forms.
  static bool _isIdeographic(int codePoint) =>
      (codePoint >= 0x2E80 && codePoint < 0xA000) ||
      (codePoint >= 0xF900 && codePoint < 0xFB00) ||
      (codePoint >= 0xFF00 && codePoint < 0xFFF0) ||
      (codePoint >= 0x20000 && codePoint < 0x40000);

  @override
  int rankOf(SystemFontFace face, String lang) {
    final order = _orderFor(lang);
    final id = _byKey[_keyOf(face.path, face.index)];
    if (order == null || id == null) return _faces.length;
    final ranks = _ranks.putIfAbsent(order.$1, () {
      final ranks = Int32List(_faces.length)..fillRange(0, _faces.length, -1);
      for (var at = 0; at < order.$2.length; at++) {
        if (ranks[order.$2[at]] < 0) ranks[order.$2[at]] = at;
      }
      for (var id = 0; id < ranks.length; id++) {
        if (ranks[id] < 0) ranks[id] = order.$2.length + id;
      }
      return _punctuationAfterIdeographs(ranks);
    });
    return ranks[id];
  }

  /// The language whose order text in [lang] follows, with the order: its
  /// own once known, the default language's until then.
  (String, Int32List)? _orderFor(String lang) {
    if (_orders[lang] case final order?) return (lang, order);
    if (_snapshot.sorts[lang] case final text?) {
      return (lang, _orders[lang] = _readOrder(text));
    }
    prepare(lang);
    if (lang == defaultLang) return null;
    return _orderFor(defaultLang);
  }

  Int32List _readOrder(String text) {
    final seen = <int>{};
    final order = <int>[];
    for (final line in text.split('\n')) {
      final id = _faceOfLine(line);
      if (id == null || !seen.add(id)) continue;
      order.add(id);
    }
    return Int32List.fromList(order);
  }

  @override
  void prepare(String lang) {
    final learn = _learn;
    if (learn == null) return;
    final patterns = [
      for (final pattern in patternsFor(lang))
        if (!_snapshot.matches.containsKey(pattern)) pattern,
    ];
    final knowsOrder = _snapshot.sorts.containsKey(lang);
    if (knowsOrder && patterns.isEmpty) return;
    if (!_learning.add(lang)) return;
    unawaited(
      learn(lang, patterns).then((learned) {
        if (learned == null) return;
        _snapshot.addAll(learned);
        _matched.clear();
        for (final listener in List.of(_listeners)) {
          listener();
        }
      }),
    );
  }

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);
}
