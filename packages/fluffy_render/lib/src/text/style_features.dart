import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// The OpenType features a style turns on or off: `font-kerning`,
/// `font-variant-ligatures` and `font-variant-numeric` by their keywords,
/// `font-variant-alternates` through the numbers the page's
/// `@font-feature-values` rules give its names, then
/// `font-feature-settings`, which wins, as Chrome applies them.
final class StyleFeatures {
  StyleFeatures(this.atoms);

  final AtomTable atoms;

  /// The page's `@font-feature-values`, as [StyleEngine.fontFeatureValues]
  /// keeps them.
  Map<String, Map<String, List<int>>> Function() values = _none;

  static Map<String, Map<String, List<int>>> _none() => const {};

  final Map<(int, int, int, int, int, int), List<ui.FontFeature>?> _cache = {};

  /// The features of [style], or `null` when it asks for none.
  List<ui.FontFeature>? of(ComputedStyle style) {
    final settings = style.rawAtom(Prop.fontFeatureSettings);
    final alternates = style.rawAtom(Prop.fontVariantAlternates);
    final numeric = style.rawAtom(Prop.fontVariantNumeric);
    final ligatures = style.rawAtom(Prop.fontVariantLigatures);
    final kerning = style.rawAtom(Prop.fontKerning);
    final none = settings < 0 && alternates < 0 && numeric < 0;
    if (none && ligatures < 0 && kerning < 0) return null;
    final key = (
      settings,
      alternates,
      numeric,
      ligatures,
      kerning,
      style.fontFamilyAtom,
    );
    if (_cache.length > 256) _cache.clear();
    return _cache.putIfAbsent(
      key,
      () => _features(
        settings,
        alternates,
        numeric,
        ligatures,
        kerning,
        style.fontFamilyAtom,
      ),
    );
  }

  /// Forgets what was worked out, when the page's rules change.
  void reset() => _cache.clear();

  static final RegExp _function = RegExp(
    r'([a-z-]+)\(\s*([^)]*)\)',
    caseSensitive: false,
  );
  static final RegExp _setting = RegExp(r'''^"(.{4})"(?:\s+(-?\d+))?$''');

  List<ui.FontFeature>? _features(
    int settings,
    int alternates,
    int numeric,
    int ligatures,
    int kerning,
    int family,
  ) {
    final features = <String, int>{};
    if (kerning >= 0) {
      switch (atoms.resolve(kerning).trim().toLowerCase()) {
        case 'none':
          features['kern'] = 0;
        case 'normal':
          features['kern'] = 1;
      }
    }
    if (ligatures >= 0) {
      for (final word in atoms.resolve(ligatures).toLowerCase().split(' ')) {
        final turned = _ligatureFeatures[word.trim()];
        if (turned == null) continue;
        for (final (tag, value) in turned) {
          features[tag] = value;
        }
      }
    }
    if (numeric >= 0) {
      for (final word in atoms.resolve(numeric).toLowerCase().split(' ')) {
        if (_numericFeatures[word.trim()] case final tag?) features[tag] = 1;
      }
    }
    if (alternates >= 0) {
      _alternates(atoms.resolve(alternates), family, features);
    }
    if (settings >= 0) {
      for (final part in atoms.resolve(settings).split(',')) {
        final match = _setting.firstMatch(part.trim());
        final tag = match?.group(1);
        if (tag == null) continue;
        features[tag] = int.tryParse(match?.group(2) ?? '') ?? 1;
      }
    }
    if (features.isEmpty) return null;
    return [
      for (final MapEntry(key: tag, value: value) in features.entries)
        ui.FontFeature(tag, value),
    ];
  }

  /// The features each keyword of `font-variant-ligatures` turns on or off.
  static const Map<String, List<(String, int)>> _ligatureFeatures = {
    'none': [('liga', 0), ('clig', 0), ('dlig', 0), ('hlig', 0), ('calt', 0)],
    'common-ligatures': [('liga', 1), ('clig', 1)],
    'no-common-ligatures': [('liga', 0), ('clig', 0)],
    'discretionary-ligatures': [('dlig', 1)],
    'no-discretionary-ligatures': [('dlig', 0)],
    'historical-ligatures': [('hlig', 1)],
    'no-historical-ligatures': [('hlig', 0)],
    'contextual': [('calt', 1)],
    'no-contextual': [('calt', 0)],
  };

  /// The feature each keyword of `font-variant-numeric` turns on.
  static const Map<String, String> _numericFeatures = {
    'lining-nums': 'lnum',
    'oldstyle-nums': 'onum',
    'proportional-nums': 'pnum',
    'tabular-nums': 'tnum',
    'diagonal-fractions': 'frac',
    'stacked-fractions': 'afrc',
    'ordinal': 'ordn',
    'slashed-zero': 'zero',
  };

  /// The features `font-variant-alternates` [text] names for the first
  /// family of [family] the page's rules give numbers.
  void _alternates(String text, int family, Map<String, int> features) {
    final table = values();
    if (table.isEmpty || family < 0) return;
    Map<String, List<int>>? named;
    for (final name in atoms.resolve(family).split(',')) {
      final key = name
          .trim()
          .replaceAll('"', '')
          .replaceAll("'", '')
          .toLowerCase();
      named = table[key];
      if (named != null) break;
    }
    if (named == null) return;
    for (final call in _function.allMatches(text)) {
      final type = (call.group(1) ?? '').toLowerCase();
      for (final argument in (call.group(2) ?? '').split(',')) {
        final numbers = named['$type:${argument.trim()}'];
        if (numbers == null || numbers.isEmpty) continue;
        _add(type, numbers, features);
      }
    }
  }

  static void _add(String type, List<int> numbers, Map<String, int> out) {
    String two(int number) => number.toString().padLeft(2, '0');
    switch (type) {
      case 'styleset':
        for (final number in numbers) {
          if (number >= 1 && number <= 20) out['ss${two(number)}'] = 1;
        }
      case 'character-variant':
        final number = numbers.first;
        if (number < 1 || number > 99) return;
        out['cv${two(number)}'] = switch (numbers.length) {
          1 => 1,
          _ => numbers[1],
        };
      case 'stylistic':
        out['salt'] = numbers.first;
      case 'swash':
        out['swsh'] = numbers.first;
        out['cswh'] = numbers.first;
      case 'ornaments':
        out['ornm'] = numbers.first;
      case 'annotation':
        out['nalt'] = numbers.first;
    }
  }
}
