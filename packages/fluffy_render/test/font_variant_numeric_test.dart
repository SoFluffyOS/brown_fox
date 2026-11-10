import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `font-variant-numeric` turns on the OpenType features of its keywords,
// inherited, before `font-feature-settings`, which wins, as Chrome
// applies them; it was not read, so tabular figures stayed proportional
// (basecamp's statistic pills, `tabular-nums` numbers each a width of
// their own where Chrome makes "84 million" and "60 million" one width).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('font-variant-numeric turns on the features of its keywords', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a { font-variant-numeric: tabular-nums }'
      '#b { font-variant-numeric: oldstyle-nums proportional-nums '
      'diagonal-fractions ordinal slashed-zero }'
      '#c { font-variant-numeric: tabular-nums; '
      'font-feature-settings: "tnum" 0 }'
      '#d { font-variant-numeric: normal }'
      '</style><p id="a">1<span id="e">2</span></p><p id="b">b</p>'
      '<p id="c">c</p><p id="d">d</p>',
    );
    List<String> features(String id) => [
      for (final feature
          in doc.layout.text.features.of(doc.layout.style(doc.byId(id))) ??
              const <ui.FontFeature>[])
        '${feature.feature} ${feature.value}',
    ];
    expect(features('a'), ['tnum 1']);
    expect(features('e'), ['tnum 1']);
    expect(features('b'), ['onum 1', 'pnum 1', 'frac 1', 'ordn 1', 'zero 1']);
    expect(features('c'), ['tnum 0']);
    expect(features('d'), isEmpty);
  });
}
