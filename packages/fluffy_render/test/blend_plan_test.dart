import 'dart:ui' as ui;

import 'package:fluffy_render/src/paint/blend_plan.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every mode the specification names is a blend mode', () {
    const modes = {
      'multiply': ui.BlendMode.multiply,
      'screen': ui.BlendMode.screen,
      'overlay': ui.BlendMode.overlay,
      'darken': ui.BlendMode.darken,
      'lighten': ui.BlendMode.lighten,
      'color-dodge': ui.BlendMode.colorDodge,
      'color-burn': ui.BlendMode.colorBurn,
      'hard-light': ui.BlendMode.hardLight,
      'soft-light': ui.BlendMode.softLight,
      'difference': ui.BlendMode.difference,
      'exclusion': ui.BlendMode.exclusion,
      'hue': ui.BlendMode.hue,
      'saturation': ui.BlendMode.saturation,
      'color': ui.BlendMode.color,
      'luminosity': ui.BlendMode.luminosity,
    };
    for (final entry in modes.entries) {
      expect(BlendPlan.parse(entry.key), entry.value, reason: entry.key);
      expect(BlendPlan.parse(entry.key.toUpperCase()), entry.value);
    }
    expect(BlendPlan.parse('normal'), isNull);
  });

  test('a page that blends nothing is not marked as using blending', () {
    final doc = layoutHtml(
      '<div style="isolation:isolate;opacity:.5">x</div>',
      css: 'body { margin: 0 }',
    );
    doc.pump(100, 100);
    expect(BlendPlan(doc.layout).isUsed, isFalse);
  });
}
