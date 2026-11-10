import 'dart:ui' as ui;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `font` set to a system font, such as `caption`, resets every longhand
// the shorthand does, the numeric, ligature and kerning features among
// them, as Chrome does; it left them as they were.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a system font resets the font features', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>'
      '#a { font-variant-numeric: tabular-nums; font-kerning: none; '
      'font-variant-ligatures: none; font: caption }'
      '</style><p id="a">a</p>',
    );
    final features =
        doc.layout.text.features.of(doc.layout.style(doc.byId('a'))) ??
        const <ui.FontFeature>[];
    expect(features, isEmpty);
  });
}
