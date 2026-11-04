import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<!DOCTYPE html><html><body><svg id="s" viewBox="0 0 10 10" '
  'preserveAspectRatio="none"><linearGradient id="g" '
  'gradientUnits="userSpaceOnUse"></linearGradient></svg>'
  '<div id="d" viewbox="x"></div></body></html>',
);

void main() {
  test('SVG names keep their mixed case for script', () {
    expect(
      page().show('''
        const g = document.getElementById('g');
        result = [g.tagName, g.localName, g.nodeName,
          document.getElementById('s').getAttributeNames().join(' '),
          g.getAttributeNames().join(' ')].join();
      '''),
      "'linearGradient,linearGradient,linearGradient,"
      "id viewBox preserveAspectRatio,id gradientUnits'",
    );
  });

  test('SVG names keep their mixed case when serialized, HTML ones not', () {
    expect(
      page().show('''
        result = document.getElementById('s').outerHTML + ' ' +
          document.getElementById('d').outerHTML;
      '''),
      '\'<svg id="s" viewBox="0 0 10 10" preserveAspectRatio="none">'
      '<linearGradient id="g" gradientUnits="userSpaceOnUse">'
      '</linearGradient></svg> <div id="d" viewbox="x"></div>\'',
    );
  });
}
