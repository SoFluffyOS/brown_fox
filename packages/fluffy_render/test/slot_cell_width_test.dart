import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// As GitHub lays out tables and pictures.
const _style = '''
table { display: block; width: max-content; max-width: 100%; overflow: auto;
  border-spacing: 0 }
td { padding: 5px 10px }
img { max-width: 100% }
''';

/// A picture of 1000 by 500, which keeps its proportions in less room.
class _Picture extends StatelessWidget {
  const _Picture(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => FittedBox(
    key: ValueKey(name),
    child: const SizedBox(width: 1000, height: 500),
  );
}

Widget _page(String html, {double width = 400}) => Directionality(
  textDirection: TextDirection.ltr,
  child: DefaultTextStyle(
    style: const TextStyle(fontSize: 10, height: 1, color: Color(0xFF000000)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(
          child: HtmlDocumentView(
            html: html,
            styleSheet: _style,
            slotBuilder: (element) => switch (element.tag) {
              'img' => HtmlSlot.inline(
                _Picture(element.attribute('src') ?? ''),
              ),
              _ => null,
            },
          ),
        ),
      ),
    ),
  ),
);

Rect _rect(WidgetTester tester, String name) =>
    tester.getRect(find.byKey(ValueKey(name)));

void main() {
  const cells =
      '<table><tr>'
      '<td width="75%"><img src="a" width="100%"></td>'
      '<td width="25%"><img src="b" width="100%"></td>'
      '</tr></table>';

  testWidgets('a picture in a cell is as wide as the cell', (tester) async {
    await tester.pumpWidget(_page(cells));
    // 300 and 100 wide, less the padding.
    expect(_rect(tester, 'a').left, 10);
    expect(_rect(tester, 'a').size, const Size(280, 140));
    expect(_rect(tester, 'b').left, 310);
    expect(_rect(tester, 'b').size, const Size(80, 40));
    // The row is as tall as the taller picture, not as one at full width.
    expect(
      tester.getSize(find.byType(HtmlDocumentView)).height,
      lessThan(170),
    );
  });

  testWidgets('it follows when the page changes its width', (tester) async {
    await tester.pumpWidget(_page(cells));
    await tester.pumpWidget(_page(cells, width: 800));
    expect(_rect(tester, 'a').size, const Size(580, 290));
    expect(_rect(tester, 'b').size, const Size(180, 90));
    await tester.pumpWidget(_page(cells));
    expect(_rect(tester, 'a').size, const Size(280, 140));
    expect(_rect(tester, 'b').size, const Size(80, 40));
  });

  testWidgets('max-width alone keeps it in a box with a width', (tester) async {
    await tester.pumpWidget(
      _page('<div style="width: 100px"><img src="a"></div>'),
    );
    expect(_rect(tester, 'a').size, const Size(100, 50));
  });

  testWidgets('a width in percent makes a small one larger', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlDocumentView(
              html: '<img src="a" width="50%">',
              styleSheet: 'body { margin: 0 }',
              slotBuilder: (element) => switch (element.tag) {
                'img' => const HtmlSlot.inline(
                  FittedBox(
                    key: ValueKey('a'),
                    child: SizedBox(width: 40, height: 20),
                  ),
                ),
                _ => null,
              },
            ),
          ),
        ),
      ),
    );
    expect(_rect(tester, 'a').size, const Size(200, 100));
  });
}
