import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `font-variant-numeric` takes `normal` or its keywords, each group at
// most once: another value is invalid, dropped by the cascade and false in
// `@supports`. The `font` shorthand resets it to `normal`, and
// `font-variant` sets it from its numeric keywords, as Chrome reads them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('font-variant-numeric is validated and reset by the shorthands', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '.t { font-variant-numeric: tabular-nums }'
      '#a { font-variant-numeric: junk }'
      '#b { font-variant-numeric: tabular-nums proportional-nums }'
      '#c { font: 12px serif }'
      '#d { font-variant: oldstyle-nums small-caps }'
      '#e { font-variant: normal }'
      '@supports (font-variant-numeric: junk) {'
      ' #f { font-variant-numeric: ordinal } }'
      '@supports (font-variant-numeric: lining-nums slashed-zero) {'
      ' #g { font-variant-numeric: ordinal } }'
      '</style><div class="t"><p id="a">a</p><p id="b">b</p>'
      '<p id="c">c</p><p id="d">d</p><p id="e">e</p></div>'
      '<p id="f">f</p><p id="g">g</p>',
    );
    List<String> features(String id) => [
      for (final feature
          in doc.layout.text.features.of(doc.layout.style(doc.byId(id))) ??
              const <ui.FontFeature>[])
        '${feature.feature} ${feature.value}',
    ];
    // Dropped, the value inherited stays.
    expect(features('a'), ['tnum 1']);
    expect(features('b'), ['tnum 1']);
    expect(features('c'), isEmpty);
    expect(features('d'), ['onum 1']);
    expect(features('e'), isEmpty);
    expect(features('f'), isEmpty);
    expect(features('g'), ['ordn 1']);
  });
}
