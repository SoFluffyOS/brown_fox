// RSS per document view, for the chat use, against plain Text widgets.
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _html =
    '<p>I updated <code>lib/main.dart</code> so the button is disabled '
    'while saving.</p><ul><li>Added a flag</li><li>Cleared it</li></ul>';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
      child: SingleChildScrollView(child: SizedBox(width: 600, child: child)),
    ),
  ),
);

Future<void> _measure(WidgetTester tester, String name, Widget Function(int) item) async {
  await tester.pumpWidget(_host(Column(children: [for (var i = 0; i < 20; i++) item(i)])));
  await tester.pumpWidget(_host(const SizedBox()));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  final before = ProcessInfo.currentRss;
  await tester.pumpWidget(_host(Column(children: [for (var i = 0; i < 300; i++) item(i)])));
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  final kb = (ProcessInfo.currentRss - before) / 1024 / 300;
  // ignore: avoid_print
  print('MEM $name ${kb.toStringAsFixed(1)} KB each');
  await tester.pumpWidget(_host(const SizedBox()));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
}

void main() {
  testWidgets('memory per view', (tester) async {
    await _measure(tester, 'text', (i) => Text('I updated lib/main.dart so the button $i is disabled while saving. Added a flag. Cleared it'));
    await _measure(tester, 'view', (i) => HtmlDocumentView(key: ValueKey(i), html: _html));
    await _measure(tester, 'view again', (i) => HtmlDocumentView(key: ValueKey(i), html: _html));
    await _measure(tester, 'text again', (i) => Text('I updated lib/main.dart so the button $i is disabled while saving. Added a flag. Cleared it'));
  });
}
