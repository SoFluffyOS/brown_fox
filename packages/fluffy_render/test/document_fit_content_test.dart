import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A document view with `fitContent` lays its page out as CSS sizes a box
/// of `width: fit-content`: as wide as its widest line, up to the width it
/// is given. In the test font each letter is as wide as the font is tall,
/// 10px here, and the view's body has no margins.
void main() {
  Widget host(Widget child, {double maxWidth = 300}) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 10, color: Color(0xFF000000)),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ),
    ),
  );

  double widthOf(WidgetTester tester) =>
      tester.getSize(find.byType(HtmlDocumentView)).width;

  group('fit content', () {
    testWidgets('a short message is as wide as its text', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>ok</p>',
            fitContent: true,
          ),
        ),
      );
      expect(widthOf(tester), 20);
    });

    testWidgets('a long paragraph takes the width it has and wraps', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          HtmlDocumentView(
            html: '<!doctype html><p>${List.filled(20, 'word').join(' ')}</p>',
            fitContent: true,
          ),
        ),
      );
      final size = tester.getSize(find.byType(HtmlDocumentView));
      expect(size.width, 300);
      expect(size.height, greaterThan(40));
    });

    testWidgets('a block widget takes the width it has', (tester) async {
      await tester.pumpWidget(
        host(
          HtmlDocumentView(
            html: '<!doctype html><p>ok</p><pre>code</pre>',
            fitContent: true,
            slotBuilder: (element) => switch (element.tag) {
              'pre' => HtmlSlot.block(
                LayoutBuilder(
                  builder: (context, constraints) => const SizedBox(height: 20),
                ),
              ),
              _ => null,
            },
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(widthOf(tester), 300);
    });

    testWidgets('the width follows the text', (tester) async {
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>ok</p>',
            fitContent: true,
          ),
        ),
      );
      expect(widthOf(tester), 20);
      await tester.pumpWidget(
        host(
          const HtmlDocumentView(
            html: '<!doctype html><p>a little longer</p>',
            fitContent: true,
          ),
        ),
      );
      expect(widthOf(tester), 150);
    });

    testWidgets('under no bound it lays out at max-content', (tester) async {
      await tester.pumpWidget(
        host(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HtmlDocumentView(
                html: '<!doctype html><p>ok</p>',
                fitContent: true,
              ),
            ],
          ),
          maxWidth: 500,
        ),
      );
      expect(widthOf(tester), 20);
    });
  });
}
