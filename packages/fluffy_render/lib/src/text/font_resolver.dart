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
    this.serif = 'serif',
    this.fallbacks = const [],
  });

  /// Family used for the `monospace` generic.
  final String monospace;

  /// Family for `sans-serif` and `system-ui`; `null` is the platform default.
  final String? sansSerif;
  final String serif;

  /// Extra fallbacks appended to every list, such as an emoji font.
  final List<String> fallbacks;

  final Map<String, ResolvedFont> _cache = {};

  /// Resolves a raw family list like `"Helvetica Neue", Arial, sans-serif`.
  ResolvedFont resolve(String? cssList) {
    if (cssList == null || cssList.isEmpty) {
      return ResolvedFont(sansSerif, fallbacks);
    }
    return _cache.putIfAbsent(cssList, () => _build(cssList));
  }

  ResolvedFont _build(String cssList) {
    final names = <String>[];
    for (final raw in cssList.split(',')) {
      final name = raw.trim().replaceAll('"', '').replaceAll("'", '');
      if (name.isEmpty) continue;
      names.add(_map(name));
    }
    final real = [
      for (final name in names)
        if (name.isNotEmpty) name,
    ];
    if (real.isEmpty) return ResolvedFont(sansSerif, fallbacks);
    return ResolvedFont(real.first, [...real.skip(1), ...fallbacks]);
  }

  String _map(String name) => switch (name.toLowerCase()) {
    'monospace' || 'ui-monospace' || 'monaspace' => monospace,
    'serif' || 'ui-serif' => serif,
    'sans-serif' ||
    'system-ui' ||
    'ui-sans-serif' ||
    '-apple-system' ||
    'blinkmacsystemfont' => sansSerif ?? '',
    _ => name,
  };
}
