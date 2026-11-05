import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome applies font-variation-settings to a font the page defines with
// @font-face, not to a font of the system (headless Chrome with Ubuntu
// Sans: 'wdth' 75 narrows a line 264.05px wide to 206.19 in the web font
// and leaves it 264.05 in the system's), and text in other settings is
// measured on its own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const path = '/usr/share/fonts/truetype/ubuntu/UbuntuSans[wdth,wght].ttf';
  final available = File(path).existsSync();

  setUpAll(() async {
    if (!available) return;
    final bytes = ByteData.sublistView(File(path).readAsBytesSync());
    for (final family in ['p_Variable', 'System Variable']) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
  });

  Map<String, double> widths(String family) {
    final fonts = FontResolver(sansSerif: 'Ahem')
      ..alias('Variable', 'p_Variable');
    final document = FluffyDocument(fonts: fonts)
      ..loadString(
        '<!DOCTYPE html><body style="margin:0;font:20px $family">'
        '<div><span id="a" style="display:inline-block">hello wonderful world</span></div>'
        '<div style="font-variation-settings:\'wdth\' 75">'
        '<span id="b" style="display:inline-block">hello wonderful world</span></div></body>',
      )
      ..pump(800, 600);
    return {
      for (final id in ['a', 'b']) id: document.boxOf(id).width,
    };
  }

  test('a web font takes its variation settings', () {
    final web = widths('Variable');
    expect(web['b'], lessThan((web['a'] ?? 0) - 20));
  }, skip: !available);

  test('a font of the system does not', () {
    final system = widths("'System Variable'");
    expect(system['b'], system['a']);
  }, skip: !available);
}
