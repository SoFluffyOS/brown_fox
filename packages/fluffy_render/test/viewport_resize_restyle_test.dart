import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A resize that flips no media rule restyles only the elements whose
/// values came from viewport units, and what inherits from them: a split
/// pane dragged over a page with one `100vw` banner restyled every element
/// of it each frame.
void main() {
  const sheet =
      '.hero { width: 50vw; height: 10vh } '
      '.big { font-size: 2vw } .big span { padding-left: 1em } '
      '.box { display: inline-block } '
      '.box::before { content: "x"; display: block; width: 25vw } '
      '.calc { width: calc(100% - 10vw) } '
      '.plain { padding: 4px }';
  final cards = [
    for (var index = 0; index < 400; index++)
      '<div class="plain"><p>card $index <b>bold</b></p></div>',
  ].join();
  const body =
      '<div id="hero" class="hero"></div>'
      '<div id="big" class="big"><span id="inner">a</span></div>'
      '<div id="box" class="box"></div>'
      '<div id="calc" class="calc"></div>';

  FluffyDocument load() {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = false;
    document.loadString(
      '<html><head><style>$sheet</style></head>'
      '<body>$body$cards</body></html>',
    );
    document.pump(1000, 600);
    return document;
  }

  test('a resize restyles the elements viewport units reach, not the page', () {
    final document = load();
    final styled = document.styles.stats.nodesStyled;
    document.pump(800, 500);
    expect(document.styles.stats.nodesStyled - styled, lessThan(20));
  });

  test('styles after the resize are those of a page loaded at that size', () {
    final document = load()..pump(800, 500);
    final fresh = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = false;
    fresh.loadString(
      '<html><head><style>$sheet</style></head>'
      '<body>$body$cards</body></html>',
    );
    fresh.pump(800, 500);
    expect(document.rect('hero'), fresh.rect('hero'));
    expect(document.rect('hero')[2], 400);
    expect(document.rect('hero')[3], 50);
    expect(document.rect('inner'), fresh.rect('inner'));
    expect(document.rect('box'), fresh.rect('box'));
    expect(document.rect('calc'), fresh.rect('calc'));
    final arena = document.arena;
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      expect(
        document.styles.styleOf(node).fontSize,
        fresh.styles.styleOf(node).fontSize,
      );
      expect(
        document.layout.borderBoxInDocument(node),
        fresh.layout.borderBoxInDocument(node),
      );
    }
  });
}
