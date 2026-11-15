import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'an element laid out, then left unstyled by a restyle past the '
    'on-demand budget, lays its siblings out again once a read styles it',
    () {
      final document =
          FluffyDocument(
              fonts: FontResolver(
                sansSerif: 'Ahem',
                monospace: 'Ahem',
                serif: 'Ahem',
              ),
            )
            ..extraSheets.add(
              'body { margin: 0 } div { height: 10px } '
              '#a { margin-bottom: 30px } #a.flat { margin-bottom: 0 }',
            );
      document.loadString('<div id="a"></div><div id="b"></div>');
      document.pump(400, 300);
      final a = document.byId('a');
      final b = document.byId('b');
      expect(document.layout.borderBoxInDocument(b).top, 40);
      // Nodes from the first on came from a parse still running, and the
      // pass has used its budget: the restyle leaves #a for a read.
      document.styles
        ..onDemandBudget = 0
        ..parsedFrom(1);
      document.arena.setAttribute(a, Atoms.classAttr, 'flat');
      document.styles.resolveDirty();
      expect(document.styles.waitsUnstyled(a), isTrue);
      // A script's style read styles it, outside layout.
      expect(document.styles.styleOf(a).pxOf(Prop.marginBottom), 0);
      document.pump(400, 300);
      expect(document.layout.borderBoxInDocument(b).top, 10);
    },
  );
}
