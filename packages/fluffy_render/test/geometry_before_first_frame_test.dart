import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a geometry read before the first frame uses the size the page '
      'will be shown at', () {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem'),
      environment: const MediaEnvironment(width: 1280, height: 800),
    );
    document.parse(
      const StringSourceText(
        '<style>body { margin: 0 } #box { height: 10px }'
        '@media (max-width: 900px) { #box { height: 50px } }</style>'
        '<div id="box"></div>',
      ),
    );
    document.applyStyles();
    final box = document.byId('box');
    document.layoutFor(box);
    final rect = document.layout.borderBoxInDocument(box);
    expect(rect.width, 1280);
    expect(rect.height, 10);
    expect(document.styles.environment.width, 1280);
    document.pump(1280, 800);
    expect(document.layout.borderBoxInDocument(box).width, 1280);
  });

  test('the box of an element made after the last layout reads, however '
      'far the tree grew since', () {
    final document = FluffyDocument(fonts: FontResolver(sansSerif: 'Ahem'));
    document.parse(const StringSourceText('<div id="box"></div>'));
    document.pump(800, 600);
    final arena = document.arena;
    final box = document.byId('box');
    var last = box;
    for (var made = 0; made < 4000; made++) {
      last = arena.createElement(Atoms.div);
      arena.appendChild(box, last);
    }
    expect(document.layout.borderBoxInDocument(last).width, 0);
    expect(
      document.layout.layoutOrigin(last),
      document.layout.layoutOrigin(box),
    );
  });
}
