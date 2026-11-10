import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `font-variant-ligatures` turns the OpenType ligature features of its
// keywords on or off, inherited, before `font-feature-settings`, which
// wins, as Chrome applies them; `font-variant` sets it and `font` resets
// it. It was dropped as unknown, though seven of the parity sites write it,
// most as `none` for code.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('font-variant-ligatures turns the features of its keywords', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a { font-variant-ligatures: none }'
      '#b { font-variant-ligatures: no-common-ligatures contextual }'
      '#c { font-variant-ligatures: none; font-feature-settings: "liga" 1 }'
      '#d { font-variant: discretionary-ligatures small-caps }'
      '#e { font-variant-ligatures: none; font: 12px serif }'
      '#f { font-variant-ligatures: common-ligatures junk }'
      '</style><p id="a">a<span id="g">g</span></p><p id="b">b</p>'
      '<p id="c">c</p><p id="d">d</p><p id="e">e</p><p id="f">f</p>',
    );
    List<String> features(String id) => [
      for (final feature
          in doc.layout.text.features.of(doc.layout.style(doc.byId(id))) ??
              const <ui.FontFeature>[])
        '${feature.feature} ${feature.value}',
    ];
    const none = ['liga 0', 'clig 0', 'dlig 0', 'hlig 0', 'calt 0'];
    expect(features('a'), none);
    expect(features('g'), none);
    expect(features('b'), ['liga 0', 'clig 0', 'calt 1']);
    expect(features('c'), ['liga 1', 'clig 0', 'dlig 0', 'hlig 0', 'calt 0']);
    expect(features('d'), ['dlig 1']);
    expect(features('e'), isEmpty);
    expect(features('f'), isEmpty);
  });
}
