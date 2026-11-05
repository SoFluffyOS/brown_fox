import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Controls the mouse holds down, drawn as Chrome's theme on Linux draws
/// them pressed: lighter accents and faces, a lighter border in a light
/// scheme and a darker one in a dark scheme. Under the mouse alone Chrome
/// draws them as they are.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> draw(String control, {bool press = true}) async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>input,button{position:absolute;margin:0;'
      'left:10px;top:10px}</style>$control',
      width: 200,
      height: 60,
    );
    final interaction = InteractionController(document)..pointerMove(16, 16, 0);
    if (press) interaction.pointerDown(16, 16, 0, buttons: 1);
    return renderPixels(document, width: 200, height: 60);
  }

  test('a pressed checkbox takes the pressed accent, light and dark', () async {
    final light = await draw('<input type="checkbox" checked>');
    expect(light.at(11, 11), 0xFF3793FF);
    final dark = await draw(
      '<input type="checkbox" checked style="color-scheme:dark">',
    );
    expect(dark.at(11, 11), 0xFF61A9FF);
    final hovered = await draw('<input type="checkbox" checked>', press: false);
    expect(hovered.at(11, 11), 0xFF0075FF);
  });

  test('an accent the page chose turns 0.11 lighter when it is dark and '
      'as much darker when it is light', () async {
    final red = await draw(
      '<input type="checkbox" checked style="accent-color:#c00">',
    );
    expect(red.at(11, 11), 0xFFFF0505);
    final yellow = await draw(
      '<input type="checkbox" checked style="accent-color:#ff0">',
    );
    expect(yellow.at(11, 11), 0xFFC7C700);
  });

  test('a pressed button with its native look takes the lighter face and '
      'border', () async {
    final light = await draw('<button>Button</button>');
    expect(light.at(10, 20), 0xFF8D8D8D);
    expect(light.at(13, 20), 0xFFF5F5F5);
    final dark = await draw(
      '<button style="color-scheme:dark">Button</button>',
    );
    expect(dark.at(13, 20), 0xFF616161);
    final styled = await draw(
      '<button style="background:#cdf">Button</button>',
    );
    expect(styled.at(13, 20), 0xFFCCDDFF);
  });
}
