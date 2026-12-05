import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _textStyle = TextStyle(fontSize: 10, color: Color(0xFF000000));

PreparedDocument _reply(String text) => PreparedDocument(
  text: text,
  format: const MarkdownFormat(),
  styleSheet: 'p { margin: 0 }',
  textStyle: _textStyle,
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: child),
    ),
  ),
);

void main() {
  testWidgets('a document prepared at a width is shown at it without being '
      'laid out again', (tester) async {
    final document = _reply('one **two** three\n\n- four\n- five');
    addTearDown(document.dispose);
    document.prepare(width: 400);
    final source = document.source;
    final made = source.generation;
    expect(source.document.layout.runsLaidOut, greaterThan(0));

    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(source.generation, made);
    expect(source.document.layout.runsLaidOut, 0);
    expect(
      tester.getSize(find.byType(HtmlDocumentView)).height,
      greaterThan(0),
    );
  });

  testWidgets('a document prepared at another width is laid out at the '
      "view's", (tester) async {
    final document = _reply('one two three four five six seven eight');
    addTearDown(document.dispose);
    document.prepare(width: 40);
    final narrow = document.source.document.layout.documentHeight;

    await tester.pumpWidget(_host(HtmlDocumentView.prepared(document)));
    expect(
      tester.getSize(find.byType(HtmlDocumentView)).height,
      lessThan(narrow),
    );
  });

  testWidgets('the preparer prepares between frames, skipping documents '
      'disposed or taken out', (tester) async {
    final preparer = DocumentPreparer();
    addTearDown(preparer.dispose);
    final first = _reply('first');
    final second = _reply('second');
    final third = _reply('third');
    final removed = _reply('removed');
    addTearDown(first.dispose);
    addTearDown(third.dispose);
    addTearDown(removed.dispose);
    for (final document in [first, second, removed, third]) {
      preparer.add(document, width: 400);
    }
    second.dispose();
    preparer.remove(removed);
    expect(first.isPrepared, isFalse);
    expect(preparer.pending, 3);

    await tester.pump(Duration.zero);
    expect(preparer.pending, 0);
    expect(first.isPrepared, isTrue);
    expect(third.isPrepared, isTrue);
    expect(second.isPrepared, isFalse);
    expect(removed.isPrepared, isFalse);
  });

  testWidgets('a disposed preparer prepares nothing', (tester) async {
    final preparer = DocumentPreparer();
    final document = _reply('later');
    addTearDown(document.dispose);
    preparer
      ..add(document, width: 400)
      ..dispose();
    await tester.pump(Duration.zero);
    expect(document.isPrepared, isFalse);
  });
}
