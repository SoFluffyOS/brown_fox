import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every name is trusted without an installed set', () {
    final resolver = FontResolver(sansSerif: 'Sans');
    final font = resolver.resolve('Verdana, Geneva, sans-serif');
    expect(font.family, 'Verdana');
    expect(font.fallbacks, ['Geneva', 'Sans']);
  });

  test('names that are not installed are skipped like a browser does', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      installed: {'liberation sans'},
      aliases: {'arial': 'Liberation Sans'},
    );
    expect(
      resolver.resolve('Verdana, Arial, sans-serif').family,
      'Liberation Sans',
    );
    // No generic family and nothing installed: the browser default, serif.
    expect(resolver.resolve('Verdana, Geneva').family, 'serif');
    expect(resolver.resolve('Verdana, sans-serif').family, 'Sans');
    expect(resolver.resolve('"Liberation Sans"').family, 'Liberation Sans');
  });

  test('a page that names no family gets the serif default of browsers', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      serif: 'Serif',
      installed: const {'serif', 'sans'},
    );
    expect(resolver.resolve(null).family, 'Serif');
    expect(resolver.resolve('').family, 'Serif');
  });

  test('platform UI names are skipped when the host lacks them', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      installed: {'liberation sans'},
      aliases: {'helvetica': 'Liberation Sans'},
    );
    expect(
      resolver.resolve('-apple-system, BlinkMacSystemFont, helvetica').family,
      'Liberation Sans',
    );
    expect(
      FontResolver(sansSerif: 'Sans').resolve('-apple-system, Arial').family,
      'Sans',
    );
  });

  test('subset fonts follow the family they extend as fallbacks', () {
    final resolver = FontResolver(sansSerif: 'Sans');
    resolver
      ..alias('Inter', 'p_Inter')
      ..addFallback('Inter', 'p_Inter~cyr')
      ..addFallback('inter', 'p_Inter~cyr');
    final font = resolver.resolve('Inter, sans-serif');
    expect(font.family, 'p_Inter');
    expect(font.fallbacks.first, 'p_Inter~cyr');
    expect(font.fallbacks.where((name) => name == 'p_Inter~cyr').length, 1);
  });

  test('a page font whose Latin face did not load draws with its other '
      'subsets but measures as the next family, as Chrome\'s primary font', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      serif: 'Serif',
      installed: const {'serif', 'sans'},
    )..addFallback('EB Garamond', 'p_EB Garamond~ext');
    final font = resolver.resolve("'EB Garamond', serif");
    expect(font.family, 'p_EB Garamond~ext');
    expect(font.metricsFamily, 'Serif');
    expect(
      resolver.primary("'EB Garamond', serif").metricsFamily,
      'Serif',
    );
    final loaded =
        FontResolver(
            sansSerif: 'Sans',
            serif: 'Serif',
            installed: const {'serif', 'sans'},
          )
          ..alias('EB Garamond', 'p_EB Garamond')
          ..addFallback('EB Garamond', 'p_EB Garamond~ext');
    expect(
      loaded.resolve("'EB Garamond', serif").metricsFamily,
      'p_EB Garamond',
    );
  });

  test('a family a page defines with @font-face is told from the system', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      aliases: const {'arial': 'Liberation Sans'},
    )..alias('Inter', 'p_Inter');
    expect(resolver.resolve('Inter, sans-serif').isWebFont, isTrue);
    expect(resolver.resolve('Arial, Inter').isWebFont, isFalse);
    expect(resolver.resolve('sans-serif').isWebFont, isFalse);
  });

  group('monospace is a family the platform has', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    const families = {
      TargetPlatform.macOS: 'Menlo',
      TargetPlatform.iOS: 'Menlo',
      TargetPlatform.windows: 'Consolas',
      TargetPlatform.linux: 'monospace',
      TargetPlatform.android: 'monospace',
    };
    for (final MapEntry(key: platform, value: family) in families.entries) {
      test('on ${platform.name}', () {
        debugDefaultTargetPlatformOverride = platform;
        final resolver = FontResolver();
        expect(resolver.resolve('monospace').family, family);
        expect(resolver.resolve('ui-monospace').family, family);
      });
    }

    test('unless the host names one', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final resolver = FontResolver(monospace: 'Editor');
      expect(resolver.resolve('monospace').family, 'Editor');
    });
  });
}
