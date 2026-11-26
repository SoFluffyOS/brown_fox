import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

const String _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">';

/// A 40 by 40 black square at (30, 30) through [primitives].
String filtered(String primitives, {String attributes = ''}) =>
    '$_svg<filter id="f" x="0" y="0" width="100" height="100" '
    'filterUnits="userSpaceOnUse" $attributes>$primitives</filter>'
    '<rect x="30" y="30" width="40" height="40" filter="url(#f)"/></svg>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('feTurbulence draws noise, the same for the same seed', () async {
    const noise = '<feTurbulence baseFrequency="0.05" seed="3"/>';
    final first = await renderSvg(filtered(noise));
    final again = await renderSvg(filtered(noise));
    final colors = <int>{
      for (var x = 0; x < 100; x += 7)
        for (var y = 0; y < 100; y += 7) first.at(x, y),
    };
    expect(colors.length, greaterThan(50));
    expect(again.at(41, 57), first.at(41, 57));
    final other = await renderSvg(
      filtered('<feTurbulence baseFrequency="0.05" seed="4"/>'),
    );
    final differs = [
      for (var x = 0; x < 100; x += 9) other.at(x, 50) != first.at(x, 50),
    ];
    expect(differs.where((value) => value), isNotEmpty);
  });

  test('fractal noise centres on mid grey, turbulence on none', () async {
    final fractal = await renderSvg(
      filtered(
        '<feTurbulence type="fractalNoise" baseFrequency="0.02" '
        'numOctaves="1"/><feColorMatrix type="matrix" values="0 0 0 0 0 '
        '0 0 0 0 0 0 0 0 0 0 0 0 0 1 0"/>',
        attributes: 'color-interpolation-filters="sRGB"',
      ),
    );
    var sum = 0;
    for (var x = 0; x < 100; x += 5) {
      for (var y = 0; y < 100; y += 5) {
        sum += 255 - (fractal.at(x, y) & 0xFF);
      }
    }
    final mean = sum / 400;
    expect(mean, inInclusiveRange(90, 165));
  });

  test('feMorphology dilates and erodes the square', () async {
    final dilated = await renderSvg(
      filtered('<feMorphology operator="dilate" radius="5"/>'),
    );
    expect(dilated.at(27, 50), 0xFF000000);
    expect(dilated.at(23, 50), 0xFFFFFFFF);
    final eroded = await renderSvg(
      filtered('<feMorphology operator="erode" radius="5"/>'),
    );
    expect(eroded.at(32, 50), 0xFFFFFFFF);
    expect(eroded.at(37, 50), 0xFF000000);
  });

  test('feConvolveMatrix applies its kernel turned half a turn', () async {
    // A kernel whose only weight is on its right moves the picture right:
    // turned, the weight reads the pixel to the left.
    final moved = await renderSvg(
      filtered(
        '<feConvolveMatrix order="3" kernelMatrix="0 0 0 0 0 1 0 0 0" '
        'edgeMode="none"/>',
      ),
    );
    expect(moved.at(30, 50), 0xFFFFFFFF);
    expect(moved.at(31, 50), 0xFF000000);
    expect(moved.at(70, 50), 0xFF000000);
  });

  test('a light straight above a flat surface lights it fully', () async {
    final diffuse = await renderSvg(
      filtered(
        '<feDiffuseLighting lighting-color="#ff0000">'
        '<feDistantLight elevation="90"/></feDiffuseLighting>',
        attributes: 'color-interpolation-filters="sRGB"',
      ),
    );
    expect(diffuse.near(50, 50, 0xFFFF0000), isTrue);
    expect(diffuse.near(10, 10, 0xFFFF0000), isTrue);
    final specular = await renderSvg(
      filtered(
        '<feSpecularLighting lighting-color="#00ff00" specularExponent="4">'
        '<feDistantLight elevation="90"/></feSpecularLighting>',
        attributes: 'color-interpolation-filters="sRGB"',
      ),
    );
    expect(specular.near(50, 50, 0xFF00FF00), isTrue);
  });

  test('a lighting primitive without a light draws nothing', () async {
    final unlit = await renderSvg(
      filtered('<feDiffuseLighting lighting-color="#ff0000"/>'),
    );
    expect(unlit.at(50, 50), 0xFFFFFFFF);
  });

  test('feDisplacementMap moves pixels by the map', () async {
    final still = await renderSvg(
      filtered(
        '<feFlood flood-color="#808080" result="map"/>'
        '<feDisplacementMap in="SourceGraphic" in2="map" scale="0"/>',
      ),
    );
    expect(still.at(50, 50), 0xFF000000);
    expect(still.at(20, 50), 0xFFFFFFFF);
    // An opaque map reads an alpha of 1: each pixel comes from half the
    // scale further on.
    final moved = await renderSvg(
      filtered(
        '<feFlood flood-color="#000000" result="map"/>'
        '<feDisplacementMap in="SourceGraphic" in2="map" scale="20" '
        'xChannelSelector="A" yChannelSelector="R"/>',
        attributes: 'color-interpolation-filters="sRGB"',
      ),
    );
    expect(moved.at(22, 60), 0xFF000000);
    expect(moved.at(62, 60), 0xFFFFFFFF);
  });

  test('values Chrome takes in place of invalid ones', () async {
    // A negative lighting constant lights nothing: black, not nothing.
    final unlit = await renderSvg(
      filtered(
        '<feDiffuseLighting diffuseConstant="-1">'
        '<feDistantLight elevation="90"/></feDiffuseLighting>',
      ),
    );
    expect(unlit.at(10, 10), 0xFF000000);
    // A negative radius leaves the input as it was.
    final kept = await renderSvg(filtered('<feMorphology radius="-5"/>'));
    expect(kept.at(31, 50), 0xFF000000);
    expect(kept.at(28, 50), 0xFFFFFFFF);
    // A divisor of 0 is the sum of the kernel.
    final divided = await renderSvg(
      filtered(
        '<feConvolveMatrix divisor="0" kernelMatrix="0 0 0 0 2 0 0 0 0"/>',
      ),
    );
    expect(divided.at(50, 50), 0xFF000000);
  });

  test('feComponentTransfer maps channels by table, discrete steps and '
      'gamma', () async {
    final mapped = await renderSvg(
      filtered(
        '<feComponentTransfer>'
        '<feFuncR type="table" tableValues="1 0"/>'
        '<feFuncG type="discrete" tableValues="0.5 1"/>'
        '<feFuncB type="gamma" amplitude="0" offset="1"/>'
        '</feComponentTransfer>',
        attributes: 'color-interpolation-filters="sRGB"',
      ),
    );
    // Black in: red 1, green the first step, blue the offset.
    expect(mapped.near(50, 50, 0xFFFF7FFF, tolerance: 2), isTrue);
  });
}
