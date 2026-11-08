import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every picture failed to load.
final class _Failed extends ReplacedSizes {
  @override
  bool isBroken(int node) => true;
}

// A picture that did not load and whose height follows its proportions
// (height: auto against its width and height attributes, or an
// aspect-ratio) stands on the baseline of the first line of its fallback
// box, near its top, as Chrome lays it out: its line keeps no descent below
// it (W3C's figures, 7px taller each). One of a set height stands on its
// bottom edge. The positions are headless Chrome's.
void main() {
  const picture = '<img id="i" width="230" height="210" src="missing.png" ';

  FluffyDocument page(String body) {
    final document = FluffyDocument(replacedSizes: _Failed());
    document.extraSheets.add(
      'body { margin: 0; font: 16px/24px sans-serif }',
    );
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  test('height: auto: its line is as tall as the picture', () {
    final document = page(
      '<div id="d">${picture}style="height:auto"><span id="s">x</span></div>',
    );
    expect(document.layout.height(document.byId('d')), 210);
  });

  test('one that shows nothing stays on the baseline', () {
    final document = page(
      '<div id="d"><img id="i" src="missing.png" alt=""><span>x</span></div>',
    );
    final picture = document.byId('i');
    expect(document.layout.height(picture), 0);
    expect(document.layout.y(picture), greaterThan(10));
  });

  test('a set height: its line keeps its descent below it', () {
    final document = page('<div id="d">$picture><span>x</span></div>');
    expect(document.layout.height(document.byId('d')), greaterThan(210));
  });
}
