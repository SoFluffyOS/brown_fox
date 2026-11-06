import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A resize across a media query's breakpoint that changes an element's
/// display type gives the boxes a page loaded at the new size has: the
/// element's box is rebuilt as the new type, its children with it.
void main() {
  const cases = [
    ('block to inline', 'display: block', 'display: inline'),
    ('block to none', 'display: block', 'display: none'),
    ('flex to block', 'display: flex; gap: 7px', 'display: block'),
    ('table to block', 'display: table', 'display: block'),
    (
      'list-item to block',
      'display: list-item; margin-left: 30px',
      'display: block',
    ),
    ('inline-block to block', 'display: inline-block', 'display: block'),
    (
      'grid to inline',
      'display: grid; grid-template-columns: 50px 50px',
      'display: inline',
    ),
  ];
  const body =
      '<div id="host">before <div id="flip" class="flip">'
      '<span id="one">one</span> <span id="two">two</span>'
      '<div id="three">three</div></div> after</div>'
      '<p id="next">next</p>';

  FluffyDocument load(String sheet, double width, {required bool onDemand}) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = onDemand;
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document.loadString(
      '<html><head><style>$sheet</style></head><body>$body</body></html>',
    );
    document.pump(width, 600);
    return document;
  }

  for (final (name, wide, narrow) in cases) {
    // A rule naming a class restyles only what it may match; one naming no
    // tag, id or class restyles everything.
    for (final (path, extra) in [
      ('restyling what the rule names', ''),
      ('restyling everything', '@media (min-width: 900px) { * { --wide: 1 } }'),
    ]) {
      final sheet =
          '.flip { background: #0a0; border: 2px solid #00f } '
          '#one { background: #f00 } #three { background: #ff0 } '
          '$extra @media (min-width: 900px) { .flip { $wide } } '
          '@media (max-width: 899px) { .flip { $narrow } }';
      for (final (from, to) in [(1000.0, 800.0), (800.0, 1000.0)]) {
        for (final (onDemand, framed) in [
          (false, false),
          (true, false),
          (true, true),
        ]) {
          final how = switch ((onDemand, framed)) {
            (_, true) => ', in sliced frames as a view resizes',
            (true, false) => ', styled on demand',
            (false, false) => '',
          };
          test('$name, $path, $from to $to$how', () async {
            final document = load(sheet, from, onDemand: onDemand);
            if (framed) {
              // A view restyles a page a slice per frame while it resizes.
              for (var frame = 0; frame < 20; frame++) {
                document.pump(to, 600, visibleBottom: 600, sliced: true);
                if (!document.restyleLeft) break;
              }
            }
            document.pump(to, 600);
            final fresh = load(sheet, to, onDemand: onDemand);
            for (final id in ['host', 'flip', 'one', 'two', 'three', 'next']) {
              final node = fresh.byId(id);
              expect(
                document.styles.styleOf(document.byId(id)).display,
                fresh.styles.styleOf(node).display,
                reason: 'display of #$id',
              );
              expect(
                document.styles.styleOf(document.byId(id)),
                fresh.styles.styleOf(node),
                reason: 'style of #$id',
              );
              expect(
                document.layout.borderBoxInDocument(document.byId(id)),
                fresh.layout.borderBoxInDocument(node),
                reason: 'box of #$id',
              );
            }
            final drawn = await renderPixels(
              document,
              width: to.toInt(),
              height: 120,
            );
            final freshDrawn = await renderPixels(
              fresh,
              width: to.toInt(),
              height: 120,
            );
            expect(
              drawn.bytes.buffer.asUint8List(),
              freshDrawn.bytes.buffer.asUint8List(),
              reason: 'pixels',
            );
          });
        }
      }
    }
  }
}
