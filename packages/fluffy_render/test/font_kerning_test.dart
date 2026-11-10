import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `font-kerning: none` turns the font's kerning off and `normal` on,
// inherited, before `font-feature-settings`, which wins, as Chrome applies
// them; `font` resets it. It was dropped as unknown (Wikipedia's math
// spans, `span.texhtml`, and GitHub's code blocks write `none`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('font-kerning turns the kerning feature', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a { font-kerning: none }'
      '#b { font-kerning: normal }'
      '#c { font-kerning: auto }'
      '#d { font-kerning: none; font-feature-settings: "kern" 1 }'
      '#e { font-kerning: none; font: 12px serif }'
      '#f { font-kerning: sometimes }'
      '</style><p id="a">a<span id="g">g</span></p><p id="b">b</p>'
      '<p id="c">c</p><p id="d">d</p><p id="e">e</p><p id="f">f</p>',
    );
    List<String> features(String id) => [
      for (final feature
          in doc.layout.text.features.of(doc.layout.style(doc.byId(id))) ??
              const <ui.FontFeature>[])
        '${feature.feature} ${feature.value}',
    ];
    expect(features('a'), ['kern 0']);
    expect(features('g'), ['kern 0']);
    expect(features('b'), ['kern 1']);
    expect(features('c'), isEmpty);
    expect(features('d'), ['kern 1']);
    expect(features('e'), isEmpty);
    expect(features('f'), isEmpty);
  });
}
