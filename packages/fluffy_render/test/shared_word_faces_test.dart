import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Words of [_html] only, fewer of them.
const _fewer = '<p>the layout of a paragraph long enough to learn</p>';

const _html =
    '<p>the cascade and the layout of a paragraph long enough to learn '
    'every word of it in one batch, as a reply in a chat is</p>'
    '<p>numbers 12 345 6.78 and <b>bold words</b> with <code>code</code></p>';

/// Documents made over one atom table, style pool and text styles, as the
/// replies of a chat are.
final class _Shared {
  final fonts = FontResolver(
    sansSerif: 'Ahem',
    monospace: 'Ahem',
    serif: 'Ahem',
  );
  final AtomTable atoms = documentAtoms();
  final StylePool pool = StylePool();
  late final TextStyleBuilder text = TextStyleBuilder(atoms, fonts);

  FluffyDocument make([String html = _html]) {
    final document = FluffyDocument(
      fonts: fonts,
      atoms: atoms,
      stylePool: pool,
      textStyles: text,
      styleOnDemand: false,
    );
    document.layout.scripts.enabled = false;
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document
      ..loadString(html)
      ..pump(400, 600);
    return document;
  }
}

void main() {
  test('documents over the same text styles measure a word once', () {
    final shared = _Shared();
    final first = shared.make();
    final measured = first.layout.plainLines.wordsMeasured;
    expect(measured, greaterThan(0));

    final second = shared.make(_fewer);
    expect(second.layout.plainLines.answered, greaterThan(0));
    // Every word of the second was measured for the first.
    expect(second.layout.plainLines.wordsMeasured, measured);
    expect(
      second.layout.documentHeight,
      _Shared().make(_fewer).layout.documentHeight,
    );
    first.dispose();
    second.dispose();
  });

  test('documents with text styles of their own measure their own words', () {
    final first = _Shared().make();
    final second = _Shared().make(_fewer);
    expect(second.layout.plainLines.wordsMeasured, greaterThan(0));
    expect(
      second.layout.plainLines.wordsMeasured,
      lessThan(first.layout.plainLines.wordsMeasured),
    );
    first.dispose();
    second.dispose();
  });

  test('shared measurements lay out as each document measuring its own', () {
    final shared = _Shared();
    final warm = shared.make();
    final verified = shared.make();
    verified.layout.plainLines.verify = true;
    verified.layout.store.invalidateAll();
    verified.layout.layoutDocument(400, 600);
    expect(verified.layout.plainLines.mismatches, 0);
    expect(verified.layout.documentHeight, warm.layout.documentHeight);
    warm.dispose();
    verified.dispose();
  });
}
