import 'package:fluffy_render/fluffy_render.dart';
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
    final resolver = FontResolver(sansSerif: 'Sans', serif: 'Serif');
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

  test('a family a page defines with @font-face is told from the system', () {
    final resolver = FontResolver(
      sansSerif: 'Sans',
      aliases: const {'arial': 'Liberation Sans'},
    )..alias('Inter', 'p_Inter');
    expect(resolver.resolve('Inter, sans-serif').isWebFont, isTrue);
    expect(resolver.resolve('Arial, Inter').isWebFont, isFalse);
    expect(resolver.resolve('sans-serif').isWebFont, isFalse);
  });
}
