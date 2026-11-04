import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The features developer.mozilla.org asks Inter for: styleset 2 through
// @font-feature-values on the root, contextual alternates off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('alternates take their numbers from @font-feature-values and '
      'font-feature-settings wins', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '@font-feature-values "Inter" { @styleset { disambiguation: 2 } '
      '@character-variant { flat: 5 2 } }'
      'html { font-family: Inter, sans-serif; '
      'font-variant-alternates: styleset(disambiguation) character-variant(flat); '
      'font-feature-settings: "calt" 0 }'
      '#b { font-feature-settings: "ss02" 0, "tnum" }'
      '#c { font-family: Other }'
      '</style><p id="a">a</p><p id="b">b</p><p id="c">c</p>',
    );
    List<String> features(String id) => [
      for (final feature
          in doc.layout.text.features.of(doc.layout.style(doc.byId(id))) ??
              const <ui.FontFeature>[])
        '${feature.feature} ${feature.value}',
    ];
    expect(features('a'), ['ss02 1', 'cv05 2', 'calt 0']);
    expect(features('b'), ['ss02 0', 'cv05 2', 'tnum 1']);
    expect(features('c'), ['calt 0']);
  });
}
