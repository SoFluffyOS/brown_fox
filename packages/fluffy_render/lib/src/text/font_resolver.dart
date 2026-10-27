import 'package:fluffy_render/src/text/font_char_widths.dart';
import 'package:fluffy_render/src/text/font_x_height.dart';

/// A resolved CSS `font-family` list for Flutter: a primary family and the
/// rest as fallbacks.
final class ResolvedFont {
  const ResolvedFont(this.family, this.fallbacks);

  final String? family;
  final List<String> fallbacks;
}

/// Maps CSS font-family lists to Flutter font families. The host decides what
/// `monospace` and `sans-serif` mean, so the preview can use the editor font.
final class FontResolver {
  FontResolver({
    this.monospace = 'monospace',
    this.sansSerif,
    this.systemUi,
    this.serif = 'serif',
    this.fallbacks = const [],
    Map<String, String> aliases = const {},
    this.installed,
  }) : aliases = Map.of(aliases);

  /// Family used for the `monospace` generic.
  final String monospace;

  /// Family for `sans-serif` and `system-ui`; `null` is the platform default.
  final String? sansSerif;

  /// Family for `system-ui` and the platform UI names; `null` uses
  /// [sansSerif].
  final String? systemUi;
  final String serif;

  /// Extra fallbacks appended to every list, such as an emoji font.
  final List<String> fallbacks;

  /// Family names that stand for another family, by lower-case name, such as
  /// `arial` for a metric-compatible font the host has.
  final Map<String, String> aliases;

  /// Makes the lower-case family [name] stand for [family], for fonts a page
  /// defines with `@font-face`.
  void alias(String name, String family) {
    aliases[name.toLowerCase()] = family;
    version++;
    _cache.clear();
  }

  /// Raised whenever a family list may resolve differently than before, so
  /// what was worked out from fonts can be told stale.
  int version = 0;

  final Map<String, List<String>> _extras = {};

  final Map<String, double> _xHeights = {};

  /// Records the x-height of the font loaded as [family], in ems, as read
  /// from its bytes.
  void setXHeight(String family, double ems) {
    _xHeights[FontXHeight.keyOf(family)] = ems;
  }

  /// The x-height of [family] in ems: as recorded for it, as known for a
  /// common font, or [FontXHeight.fallback].
  double xHeightOf(String family) {
    final key = FontXHeight.keyOf(family);
    return _xHeights[key] ?? FontXHeight.known[key] ?? FontXHeight.fallback;
  }

  final Map<String, CharWidths> _charWidths = {};

  /// Records the average and widest character of the font loaded as
  /// [family], in ems, as read from its bytes.
  void setCharWidths(String family, CharWidths widths) {
    _charWidths[FontCharWidths.keyOf(family)] = widths;
  }

  /// The average and widest character of [family] in ems: as recorded for
  /// it, as known for a common font, or [FontCharWidths.fallback].
  CharWidths charWidthsOf(String family) {
    final key = FontCharWidths.keyOf(family);
    return _charWidths[key] ??
        FontCharWidths.known[key] ??
        FontCharWidths.fallback;
  }

  /// Adds [family] as a fallback right after the family [name] stands for, so
  /// a page font split into `unicode-range` subsets covers every script.
  void addFallback(String name, String family) {
    final list = _extras.putIfAbsent(name.toLowerCase(), () => []);
    if (!list.contains(family)) list.add(family);
    version++;
    _cache.clear();
  }

  /// Lower-case names of the families the host really has. When set, a name
  /// that is neither installed nor aliased is skipped, so the next family in
  /// the CSS list is used, as a browser does, instead of the engine's
  /// last-resort font. `null` trusts every name.
  final Set<String>? installed;

  final Map<String, ResolvedFont> _cache = {};

  /// Resolves a raw family list like `"Helvetica Neue", Arial, sans-serif`.
  ResolvedFont resolve(String? cssList) {
    if (cssList == null || cssList.isEmpty) {
      return _cache.putIfAbsent(
        '',
        () => ResolvedFont(_map('serif'), fallbacks),
      );
    }
    return _cache.putIfAbsent(cssList, () => _build(cssList));
  }

  ResolvedFont _build(String cssList) {
    final names = <String>[];
    for (final raw in cssList.split(',')) {
      final name = raw.trim().replaceAll('"', '').replaceAll("'", '');
      if (name.isEmpty) continue;
      names.add(_map(name));
      if (_extras[name.toLowerCase()] case final extras?) names.addAll(extras);
    }
    final real = [
      for (final name in names)
        if (name.isNotEmpty) name,
    ];
    if (real.isEmpty) return ResolvedFont(_map('serif'), fallbacks);
    return ResolvedFont(real.first, [...real.skip(1), ...fallbacks]);
  }

  String _map(String name) {
    final lower = name.toLowerCase();
    final mapped = _generic(name);
    // Platform UI font names exist only where the host says they do.
    if (lower == '-apple-system' || lower == 'blinkmacsystemfont') {
      final available = installed;
      if (available != null && !available.contains(lower)) return '';
      return mapped;
    }
    if (_genericNames.contains(lower)) return mapped;
    if (aliases.isEmpty && installed == null) return mapped;
    if (aliases[lower] case final alias?) return alias;
    final available = installed;
    if (available == null || available.contains(lower)) return mapped;
    return '';
  }

  static const _genericNames = {
    'monospace',
    'ui-monospace',
    'monaspace',
    'serif',
    'ui-serif',
    'sans-serif',
    'system-ui',
    'ui-sans-serif',
    '-apple-system',
    'blinkmacsystemfont',
  };

  String _generic(String name) => switch (name.toLowerCase()) {
    'monospace' || 'ui-monospace' || 'monaspace' => monospace,
    'serif' || 'ui-serif' => serif,
    'sans-serif' => sansSerif ?? '',
    'system-ui' ||
    'ui-sans-serif' ||
    '-apple-system' ||
    'blinkmacsystemfont' => systemUi ?? sansSerif ?? '',
    _ => name,
  };
}
