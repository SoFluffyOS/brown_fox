import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style = 'p { margin: 0 0 10px } body { margin: 0 }';

/// Thirty paragraphs, one line each, 30 pixels apart: the test font's line
/// is 20 pixels tall, and each paragraph has 10 below it.
final _markdown = [for (var line = 0; line < 30; line++) 'Line $line'].join(
  '\n\n',
);

/// An edited page in a view 100 pixels tall, scrolled by [scroll].
class _Host extends StatefulWidget {
  const _Host(this.scroll);

  final ScrollController scroll;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String markdown = _markdown;
  late final DocumentEditing editing = DocumentEditing(
    onChange: (change) => setState(() => markdown = change.applyTo(markdown)),
    blinks: false,
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 10,
          height: 2,
          color: Color(0xFF000000),
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 100,
            child: SingleChildScrollView(
              controller: widget.scroll,
              child: HtmlDocumentView(
                html: markdown,
                format: const MarkdownFormat(),
                styleSheet: _style,
                editing: editing,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Shows the page scrolled 300 pixels down: lines 10 to 12 whole, line 13
/// cut off at the bottom.
Future<ScrollController> _pumpScrolled(WidgetTester tester) async {
  final scroll = ScrollController(initialScrollOffset: 300);
  addTearDown(scroll.dispose);
  await tester.pumpWidget(_Host(scroll));
  await tester.pump();
  expect(scroll.offset, 300);
  return scroll;
}

Offset _view(WidgetTester tester) =>
    tester.getTopLeft(find.byType(SingleChildScrollView));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('a click on a line cut off at the bottom of the view places '
      'the caret without scrolling', (tester) async {
    final scroll = await _pumpScrolled(tester);

    await tester.tapAt(_view(tester) + const Offset(11, 95));
    await _settle(tester);

    expect(scroll.offset, 300);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a click on the top line of the view places the caret '
      'without scrolling', (tester) async {
    final scroll = await _pumpScrolled(tester);

    await tester.tapAt(_view(tester) + const Offset(11, 5));
    await _settle(tester);

    expect(scroll.offset, 300);
  });

  testWidgets('a double click selects a word without scrolling', (
    tester,
  ) async {
    final scroll = await _pumpScrolled(tester);

    final at = _view(tester) + const Offset(11, 95);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await _settle(tester);

    expect(scroll.offset, 300);
  });

  testWidgets('a caret moved down by a key past the view scrolls it into '
      'view with a line to spare', (tester) async {
    final scroll = await _pumpScrolled(tester);
    await tester.tapAt(_view(tester) + const Offset(11, 65));
    await _settle(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(tester);

    expect(scroll.offset, greaterThan(300));
  });

  testWidgets('a selection dragged below the view scrolls to keep its end '
      'in view', (tester) async {
    final scroll = await _pumpScrolled(tester);
    final view = _view(tester);

    final gesture = await tester.startGesture(
      view + const Offset(11, 35),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(view + const Offset(11, 155));
    await _settle(tester);
    await gesture.up();
    await tester.pump();

    expect(scroll.offset, greaterThan(300));
  });
}
