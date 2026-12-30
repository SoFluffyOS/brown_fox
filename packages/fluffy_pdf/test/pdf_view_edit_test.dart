import 'dart:async';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/view/pdf_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'form_builder.dart';
import 'view_tester.dart';

/// Shows the form at two logical pixels to the point.
Future<PdfViewController> _showForm(
  WidgetTester tester, {
  PdfEditing? editing = const PdfEditing(),
}) async {
  final controller = await showPdf(
    tester,
    (source, controller) => PdfView(
      source,
      controller: controller,
      hasDoubleTapZoom: false,
      isSelectable: false,
      editing: editing,
    ),
    source: PdfSourceRef.bytes(formPdf()),
    isReady: (controller) => controller.isReady,
  );
  await _rest(tester);
  return controller;
}

/// Lets the engine answer and the view settle.
Future<void> _rest(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    }
  });
}

Future<void> _tap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at * 2);
  await _rest(tester);
}

Future<Map<String, List<String>>> _data(
  WidgetTester tester,
  PdfViewController controller,
) async =>
    await tester.runAsync(() async => controller.document?.formData()) ??
    const {};

void main() {
  testWidgets('types into fields, and goes on with tab', (tester) async {
    final changes = <String>[];
    final controller = await _showForm(
      tester,
      editing: PdfEditing(
        onFieldChanged: (field) => changes.add('${field.name}=${field.value}'),
      ),
    );
    await _tap(tester, const Offset(100, 50));
    expect(find.byType(EditableText), findsOneWidget);
    // Right over the field.
    expect(
      tester.getRect(find.byType(EditableText)).center.dy,
      moreOrLessEquals(100, epsilon: 2),
    );
    await tester.enterText(find.byType(EditableText), 'Ada');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _rest(tester);
    expect(changes, ['person.name=Ada']);
    // The next one has something to choose.
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Japan'));
    await _rest(tester);
    expect(find.text('Japan'), findsNothing);

    // Leaving a field is enough for what was typed to count.
    await _tap(tester, const Offset(100, 140));
    await tester.enterText(find.byType(EditableText), 'Once\nmore');
    await _tap(tester, const Offset(300, 280));
    expect(find.byType(EditableText), findsNothing);

    // Escape is for changing one's mind.
    await _tap(tester, const Offset(100, 50));
    await tester.enterText(find.byType(EditableText), 'Eve');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _rest(tester);
    final data = await _data(tester, controller);
    expect(data['person.name'], ['Ada']);
    expect(data['country'], ['jp']);
    expect(data['story'], ['Once\nmore']);
  });

  testWidgets('ticks and chooses with a tap', (tester) async {
    final controller = await _showForm(tester);
    await _tap(tester, const Offset(210, 50));
    await _tap(tester, const Offset(250, 50));
    await _tap(tester, const Offset(280, 50));
    // Two lines of a list.
    await _tap(tester, const Offset(250, 88));
    await _tap(tester, const Offset(250, 116));
    var data = await _data(tester, controller);
    expect(data['agree'], ['On']);
    expect(data['color'], ['blue']);
    expect(data['pets'], ['cat', 'fox']);
    await _tap(tester, const Offset(210, 50));
    await _tap(tester, const Offset(280, 50));
    data = await _data(tester, controller);
    expect(data['agree'], isEmpty);
    expect(data['color'], ['blue']);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _rest(tester);
    data = await _data(tester, controller);
    expect(data['agree'], ['On']);
  });

  testWidgets('signs with a finger', (tester) async {
    final controller = await _showForm(tester);
    await _tap(tester, const Offset(300, 180));
    final sheet = tester.getRect(find.byType(AspectRatio));
    await tester.dragFrom(
      sheet.center - const Offset(60, 0),
      const Offset(120, 20),
    );
    await tester.pump();
    await tester.tap(find.text('Done'));
    await _rest(tester);
    expect(find.text('Done'), findsNothing);
    final fields = await tester.runAsync(
      () async => controller.document?.fields(),
    );
    expect(fields?.last.isFilled, isTrue);
  });

  testWidgets('only shows a form without editing', (tester) async {
    final controller = await _showForm(tester, editing: null);
    await _tap(tester, const Offset(100, 50));
    await _tap(tester, const Offset(210, 50));
    expect(find.byType(EditableText), findsNothing);
    expect(controller.document?.canUndo, isFalse);
  });

  testWidgets('keeps the page in view while it changes', (tester) async {
    final controller = await _showForm(tester);
    final document = controller.document;
    if (document == null) fail('There is no document.');
    final surface = find.byType(PdfSurface);
    final showsPage = paints..something((method, _) => method == #drawPicture);
    expect(surface, showsPage);
    bool isMatch(Finder finder) =>
        (showsPage as Matcher).matches(finder, <Object?, Object?>{});
    var isBlank = false;
    var frames = 0;
    await tester.runAsync(() async {
      var isDone = false;
      unawaited(
        document.setField('agree', 'On').then((_) => isDone = true),
      );
      while (!isDone || frames < 20) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        isBlank = isBlank || !isMatch(surface);
        frames++;
      }
    });
    expect(isBlank, isFalse);
  });

  testWidgets('keeps the fields in view while the page changes', (
    tester,
  ) async {
    const color = Color(0xFF123456);
    final controller = await _showForm(
      tester,
      editing: const PdfEditing(fieldColor: color),
    );
    final document = controller.document;
    if (document == null) fail('There is no document.');
    final showsFields = paints
      ..something(
        (method, arguments) =>
            method == #drawRect &&
            (arguments.last as Paint).color.toARGB32() == color.toARGB32(),
      );
    bool isShown() => (showsFields as Matcher).matches(
      find.byType(PdfSurface),
      <Object?, Object?>{},
    );
    expect(isShown(), isTrue);
    var missing = 0;
    await tester.runAsync(() async {
      for (var i = 0; i < 3; i++) {
        unawaited(
          document.addAnnotation(
            PdfAnnotationKind.ink,
            page: 0,
            strokes: [
              [10, 10.0 + i, 90, 10.0 + i],
            ],
          ),
        );
        for (var frame = 0; frame < 15; frame++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
          await tester.pump(const Duration(milliseconds: 1));
          if (!isShown()) missing++;
        }
      }
    });
    expect(missing, 0);
    // They are up to date all the same.
    await _tap(tester, const Offset(210, 50));
    await _tap(tester, const Offset(210, 50));
    expect((await _data(tester, controller))['agree'], isEmpty);
  });

  testWidgets('marks selected text and changes the mark', (tester) async {
    PdfAnnotation? selected;
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(
        source,
        controller: controller,
        hasDoubleTapZoom: false,
        editing: PdfEditing(
          author: 'Fox',
          onAnnotationSelected: (annotation) => selected = annotation,
        ),
      ),
      isReady: (controller) => controller.isReady,
    );
    await _rest(tester);
    Future<List<PdfAnnotation>> read() async =>
        await tester.runAsync(
          () async => controller.document?.annotations(0),
        ) ??
        const [];

    // "here" of "Page 0 here", letters of 12 points from 20 on.
    const word = Offset(20 + 12 * 8, 54);
    await tester.longPressAt(word * 2);
    await _rest(tester);
    expect(controller.selectionBoxes.keys, [0]);
    await tester.tap(find.text('Highlight'));
    await _rest(tester);
    expect(controller.hasSelection, isFalse);
    final mark = (await read()).single;
    expect(mark.kind, PdfAnnotationKind.highlight);
    expect(mark.author, 'Fox');
    expect(mark.bounds.first, moreOrLessEquals(20 + 12 * 7, epsilon: 1));

    // A tap waits for a second one, which would select a word.
    await tester.tapAt(word * 2);
    await tester.pump(const Duration(milliseconds: 400));
    await _rest(tester);
    expect(selected, mark);
    expect(controller.selectedAnnotation, mark);
    await tester.tap(find.text('Delete'));
    await _rest(tester);
    expect(await read(), isEmpty);
    expect(selected, isNull);

    // With a marker in hand, selecting is enough.
    controller.markMode = PdfAnnotationKind.underline;
    await tester.longPressAt(word * 2);
    await _rest(tester);
    expect((await read()).single.kind, PdfAnnotationKind.underline);
  });

  testWidgets('puts notes where the page is tapped', (tester) async {
    final controller = await _showForm(tester);
    controller.markMode = PdfAnnotationKind.note;
    await _tap(tester, const Offset(300, 20));
    controller.markMode = null;
    expect(find.text('Write a note'), findsOneWidget);
    expect(tester.getSize(find.byType(EditableText)).width, greaterThan(200));
    await tester.enterText(find.byType(EditableText), 'Remember the fox');
    await _tap(tester, const Offset(20, 280));
    final notes = await tester.runAsync(
      () async => controller.document?.annotations(0),
    );
    expect(notes?.single.text, 'Remember the fox');
    expect(notes?.single.boxes.take(2), [300, 20]);
    await _tap(tester, const Offset(310, 30));
    expect(find.text('Remember the fox'), findsOneWidget);
  });

  testWidgets('fields can have widgets of the app', (tester) async {
    PdfFieldEdit? last;
    final controller = await _showForm(
      tester,
      editing: PdfEditing(
        fieldBuilder: (context, edit) {
          last = edit;
          return switch (edit.field.kind) {
            PdfFieldKind.text => edit.over(
              GestureDetector(
                onTap: () =>
                    edit.fill([...edit.field.values, 'x'].take(1).toList()),
                child: Text('<${edit.field.value}>'),
              ),
            ),
            PdfFieldKind.signature => edit.beside(
              GestureDetector(
                onTap: () async {
                  await edit.sign(const [
                    [Offset.zero, Offset(1, 1)],
                  ], aspect: 2);
                  edit.close();
                },
                child: const Text('Sign it'),
              ),
            ),
            _ => null,
          };
        },
      ),
    );
    await _tap(tester, const Offset(100, 50));
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('<>'), findsOneWidget);
    expect(tester.getRect(find.byType(GestureDetector).last), last?.area);
    // It is told what is in the field now, and stays.
    await tester.tap(find.text('<>'));
    await _rest(tester);
    expect(find.text('<x>'), findsOneWidget);
    // Back to nothing, which is what it said when it was opened.
    await tester.runAsync(() async => last?.fill(const []));
    await _rest(tester);
    expect(find.text('<>'), findsOneWidget);

    // Null leaves a kind to the package.
    await tester.runAsync(() async => last?.next());
    await _rest(tester);
    expect(find.text('Japan'), findsOneWidget);
    expect(controller.openField?.name, 'country');
    controller.openField = null;
    await _rest(tester);
    expect(find.text('Japan'), findsNothing);

    await _tap(tester, const Offset(300, 180));
    await tester.tap(find.text('Sign it'));
    await _rest(tester);
    expect(find.text('Sign it'), findsNothing);
    final fields = await tester.runAsync(
      () async => controller.document?.fields(),
    );
    expect(fields?.last.isFilled, isTrue);
  });

  testWidgets('marks can have widgets of the app', (tester) async {
    final controller = await _showForm(
      tester,
      editing: PdfEditing(
        annotationBuilder: (context, edit) => edit.beside(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(edit.annotation.text),
              GestureDetector(
                onTap: () => edit.update(text: 'Seen'),
                child: const Text('See'),
              ),
              GestureDetector(
                onTap: edit.remove,
                child: const Text('Remove'),
              ),
            ],
          ),
        ),
      ),
    );
    controller.markMode = PdfAnnotationKind.note;
    await _tap(tester, const Offset(300, 20));
    await tester.tap(find.text('See'));
    await _rest(tester);
    expect(find.text('Seen'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await _rest(tester);
    expect(find.text('See'), findsNothing);
    final notes = await tester.runAsync(
      () async => controller.document?.annotations(0),
    );
    expect(notes, isEmpty);
  });

  testWidgets('editing can be turned on and off', (tester) async {
    final source = PdfSourceRef.bytes(formPdf());
    final controller = await showPdf(
      tester,
      (source, controller) => PdfView(source, controller: controller),
      source: source,
      isReady: (controller) => controller.isReady,
    );
    await _rest(tester);
    for (final editing in [const PdfEditing(), null]) {
      await pumpPdf(
        tester,
        PdfView(
          source,
          controller: controller,
          editing: editing,
          hasDoubleTapZoom: false,
          isSelectable: false,
        ),
      );
      await _rest(tester);
      await _tap(tester, const Offset(100, 50));
      expect(
        find.byType(EditableText).evaluate().isNotEmpty,
        editing != null,
      );
    }
    // Changes from code show all the same.
    await tester.runAsync(
      () async => controller.document?.setField('agree', 'On'),
    );
    await _rest(tester);
    expect((await _data(tester, controller))['agree'], ['On']);
  });
}
