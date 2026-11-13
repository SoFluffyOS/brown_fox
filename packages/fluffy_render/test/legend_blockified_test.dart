import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// A legend is a block box whatever display it is given, as Blink computes
// it: a rendered legend set inline stands a line tall in the fieldset's
// border, and a later legend set inline fills the fieldset's width, as
// headless Chrome lays them out.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument();
    document.extraSheets.add('body { margin: 0; font: 16px/20px sans-serif }');
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  test('a rendered legend set inline is a line and its padding tall', () {
    final document = page(
      '<fieldset style="width:300px">'
      '<legend id="l" style="display:inline;padding:3px">Inline</legend>'
      'text</fieldset>',
    );
    expect(document.layout.height(document.byId('l')), 26);
  });

  test('a later legend set inline is a block as wide as the fieldset', () {
    final document = page(
      '<fieldset style="width:300px"><legend>One</legend>'
      '<legend id="l" style="display:inline">Two</legend>text</fieldset>',
    );
    final legend = document.byId('l');
    expect(document.layout.width(legend), 300);
    expect(document.layout.height(legend), 20);
  });
}
