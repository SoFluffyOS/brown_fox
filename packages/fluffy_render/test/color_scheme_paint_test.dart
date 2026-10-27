import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _text = '<p style="margin:0;font-size:10px">x</p>';
const _dark = MediaEnvironment(
  width: 200,
  height: 100,
  darkDefaults: true,
  prefersDark: true,
);

Future<Pixels> _render(
  String html, {
  String css = '',
  MediaEnvironment? environment,
}) {
  final doc = layoutHtml(html, css: css, width: 200, height: 100);
  if (environment != null) doc.setEnvironment(environment);
  return renderPixels(doc, width: 200, height: 100);
}

void main() {
  test('color-scheme: dark paints the dark canvas and light text', () async {
    final pixels = await _render(_text, css: ':root { color-scheme: dark }');
    expect(pixels.at(150, 60), 0xFF121212);
    expect(pixels.at(5, 5), 0xFFFFFFFF);
  });

  test(
    'a page with a background of its own keeps it in dark defaults',
    () async {
      final pixels = await _render(
        _text,
        css: 'body { background: #fff }',
        environment: _dark,
      );
      expect(pixels.at(150, 60), 0xFFFFFFFF);
      expect(pixels.at(5, 5), 0xFF000000);
    },
  );

  test('a plain page is painted on the canvas the host chose', () async {
    final pixels = await _render(
      _text,
      environment: const MediaEnvironment(
        width: 200,
        height: 100,
        darkDefaults: true,
        prefersDark: true,
        darkCanvas: 0xFF1E2024,
      ),
    );
    expect(pixels.at(150, 60), 0xFF1E2024);
    expect(pixels.at(5, 5), 0xFFFFFFFF);
  });

  test('a plain page is dark in dark defaults and light without', () async {
    final dark = await _render(_text, environment: _dark);
    expect(dark.at(150, 60), 0xFF121212);
    expect(dark.at(5, 5), 0xFFFFFFFF);
    final light = await _render(_text);
    expect(light.at(150, 60), 0xFFFFFFFF);
    expect(light.at(5, 5), 0xFF000000);
  });

  test(
    'a page that says color-scheme: light stays light in dark defaults',
    () async {
      final pixels = await _render(
        _text,
        css: ':root { color-scheme: light }',
        environment: _dark,
      );
      expect(pixels.at(150, 60), 0xFFFFFFFF);
      expect(pixels.at(5, 5), 0xFF000000);
    },
  );
}
