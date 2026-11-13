import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// The absolutely positioned children of a positioned fieldset are placed in
// its padding box less the room its legend takes below the border, as
// headless Chrome places them in the fieldset's anonymous content box.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument();
    document.extraSheets.add(
      'body { margin: 0; font: 16px/20px sans-serif } '
      'fieldset { position: relative; height: 100px; padding: 10px; '
      'border: 2px solid } '
      'legend { line-height: 40px } '
      '.a { position: absolute; width: 10px }',
    );
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  test('top and bottom insets measure from below the legend', () {
    final document = page(
      '<fieldset id="f"><legend>Big</legend>'
      '<div class="a" id="t" style="top:0;height:10px"></div>'
      '<div class="a" id="s" style="top:0;bottom:0"></div>'
      '<div class="a" id="h" style="top:0;height:50%"></div>'
      '<div class="a" id="b" style="bottom:0;height:10px"></div>'
      'text</fieldset>',
    );
    final layout = document.layout;
    final top = layout.y(document.byId('f'));
    // The legend stands 40px tall in the 2px border: 38px of room.
    expect(layout.y(document.byId('t')) - top, 40);
    expect(layout.height(document.byId('s')), 120 - 38);
    expect(layout.height(document.byId('h')), (120 - 38) / 2);
    expect(layout.y(document.byId('b')) - top, 2 + 120 - 10);
  });

  test('a fieldset without a legend keeps its padding box', () {
    final document = page(
      '<fieldset id="f"><div class="a" id="t" style="top:0;height:10px">'
      '</div>text</fieldset>',
    );
    final layout = document.layout;
    expect(layout.y(document.byId('t')) - layout.y(document.byId('f')), 2);
  });
}
