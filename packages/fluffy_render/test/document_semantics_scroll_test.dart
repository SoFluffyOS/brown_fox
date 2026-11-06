import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What one semantics update sent: its nodes, the children they list and
/// the characters of their labels.
final class _Sent {
  var nodes = 0;
  var children = 0;
  var labelCharacters = 0;
}

/// Counts what each semantics update sends, instead of sending it.
final class _CountingBuilder implements ui.SemanticsUpdateBuilder {
  _CountingBuilder(this.sent);

  final _Sent sent;
  final _empty = ui.SemanticsUpdateBuilder();

  @override
  ui.SemanticsUpdate build() => _empty.build();

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #updateNode) return null;
    final arguments = invocation.namedArguments;
    sent
      ..nodes += 1
      ..children += (arguments[#childrenInTraversalOrder] as List).length
      ..labelCharacters += (arguments[#label] as String).length;
    return null;
  }
}

_Sent? _counting;

final class _CountingBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      switch (_counting) {
        final sent? => _CountingBuilder(sent),
        null => super.createSemanticsUpdateBuilder(),
      };
}

HtmlSlot? _codeBlock(HtmlSlotElement element) => switch (element.tag) {
  'pre' => HtmlSlot.block(
    SizedBox(
      height: 40,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: element.text,
            child: const SizedBox(height: 20),
          ),
          Semantics(
            container: true,
            button: true,
            label: 'Copy',
            onTap: () {},
            child: const SizedBox(height: 20),
          ),
        ],
      ),
    ),
  ),
  _ => null,
};

void main() {
  _CountingBinding();

  testWidgets('a scroll frame sends the few nodes it moved, not the page', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const blocks = 200;
    final html = [
      for (var index = 0; index < blocks; index++)
        '<h2>Part $index</h2><p>Words of part $index.</p>'
            '<pre>code $index</pre>',
    ].join();
    await tester.pumpWidget(
      Directionality(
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
                height: 300,
                child: SingleChildScrollView(
                  controller: controller,
                  child: HtmlDocumentView(
                    html: html,
                    styleSheet: 'body, h2, p, pre { margin: 0 }',
                    slotBuilder: _codeBlock,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final frames = <_Sent>[];
    final end = controller.position.maxScrollExtent;
    for (var offset = 50.0; offset < end; offset += 50) {
      controller.jumpTo(offset);
      final sent = _counting = _Sent();
      await tester.pump();
      _counting = null;
      frames.add(sent);
      // A frame the window of built widgets moved in follows a scroll.
      await tester.pump();
    }
    expect(frames.length, greaterThan(100));
    int median(int Function(_Sent sent) value) {
      final values = [for (final sent in frames) value(sent)]..sort();
      return values[values.length ~/ 2];
    }

    int most(int Function(_Sent sent) value) => frames
        .map(value)
        .reduce(
          (a, b) => switch (a > b) {
            true => a,
            false => b,
          },
        );

    // The scroll view's node, the page's and the widgets an edge of the
    // view crossed, listing the page's groups: not every paragraph and
    // widget, nor the page's text.
    expect(median((sent) => sent.nodes), lessThanOrEqualTo(6));
    expect(median((sent) => sent.children), lessThanOrEqualTo(30));
    expect(median((sent) => sent.labelCharacters), lessThanOrEqualTo(40));
    expect(most((sent) => sent.children), lessThan(blocks));
    expect(most((sent) => sent.labelCharacters), lessThan(blocks * 10));

    // All the text and every widget's text is still read.
    final document = tester.getSemantics(find.byType(HtmlDocumentView));
    final labels = <String>[];
    void read(SemanticsNode node) {
      if (node.label.isNotEmpty) labels.add(node.label);
      node.visitChildren((child) {
        read(child);
        return true;
      });
    }

    read(document);
    final text = labels.join('\n');
    for (var index = 0; index < blocks; index++) {
      expect(text, contains('Words of part $index.'));
      expect(text, contains('code $index'));
    }
    semantics.dispose();
  });
}
