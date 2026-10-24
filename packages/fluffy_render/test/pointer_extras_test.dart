import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _page =
    '<a href="/next" title="Go on" style="display:block;height:20px">'
    'next page</a>'
    '<img src="cat.png" style="display:block;width:40px;height:20px">'
    '<p style="margin:0;height:20px">plain words</p>'
    '<input id="f" value="typed" style="display:block;height:20px">';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

final class _Cancels implements ScriptHost {
  _Cancels(this.atoms);

  final AtomTable atoms;

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeWindowListeners(DomEvent event) {}

  @override
  void invokeListeners(DomEvent event) {
    if (atoms.resolve(event.type) == 'contextmenu') {
      event.defaultPrevented = true;
    }
  }
}

void main() {
  late List<(ContextMenuTarget, Offset)> menus;
  late List<String?> links;

  Future<FluffyDocument> show(
    WidgetTester tester, {
    String html = _page,
  }) async {
    menus = [];
    links = [];
    final document = _document(html);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: HtmlView(
              document: document,
              onContextMenu: (target, at) => menus.add((target, at)),
              onHoverLink: links.add,
              modifierInspects: false,
            ),
          ),
        ),
      ),
    );
    return document;
  }

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    final mouse = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await mouse.up();
    await tester.pump();
  }

  testWidgets('a right click asks for a menu with the link under it', (
    tester,
  ) async {
    await show(tester);
    await rightClick(tester, const Offset(5, 5));
    final (target, at) = menus.single;
    expect(target.link, '/next');
    expect(target.image, isNull);
    expect(at, const Offset(5, 5));
  });

  testWidgets('the menu knows images, fields and the selection', (
    tester,
  ) async {
    await show(tester);
    await rightClick(tester, const Offset(5, 25));
    expect(menus.last.$1.image, 'cat.png');
    await tester.tapAt(const Offset(5, 65));
    await tester.pump();
    await rightClick(tester, const Offset(5, 65));
    expect(menus.last.$1.editable, isTrue);
    await tester.tapAt(const Offset(5, 45));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(5, 45));
    await tester.pump();
    await rightClick(tester, const Offset(5, 45));
    expect(menus.last.$1.selectedText, 'plain');
    expect(menus.last.$1.editable, isFalse);
  });

  testWidgets('the menu can copy, cut, paste and select all', (tester) async {
    final clipboard = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        if (call.method == 'Clipboard.getData') return {'text': '!'};
        return null;
      },
    );
    final document = await show(tester);
    await tester.tapAt(const Offset(5, 65));
    await tester.pump();
    await rightClick(tester, const Offset(5, 65));
    final field = menus.last.$1;
    field.selectAll?.call();
    field.copy?.call();
    expect(clipboard, ['typed']);
    field.cut?.call();
    field.paste?.call();
    await tester.pump();
    expect(document.arena.controls.value(document.byId('f')), '!');
  });

  testWidgets('an app menu reaches the page through the text intents', (
    tester,
  ) async {
    final clipboard = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await show(tester);
    await tester.tapAt(const Offset(150, 45));
    final context = primaryFocus?.context;
    expect(context, isNotNull);
    if (context == null) return;
    Actions.invoke(
      context,
      const SelectAllTextIntent(SelectionChangedCause.keyboard),
    );
    Actions.invoke(
      context,
      CopySelectionTextIntent.copy,
    );
    expect(clipboard.single, startsWith('next page'));
  });

  testWidgets('a page that cancels contextmenu shows its own', (
    tester,
  ) async {
    final document = await show(tester);
    document.scripts = _Cancels(document.arena.atoms);
    for (var node = 0; node < document.arena.length; node++) {
      document.arena.stateFlags[node] |= StateFlags.hasListener;
    }
    await rightClick(tester, const Offset(5, 5));
    expect(menus, isEmpty);
  });

  testWidgets(
    'a Ctrl click on a Mac is a right click',
    (tester) async {
      await show(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(const Offset(5, 5));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(menus.single.$1.link, '/next');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('the link under the pointer is reported as it changes', (
    tester,
  ) async {
    await show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(150, 45));
    await mouse.moveTo(const Offset(5, 5));
    await mouse.moveTo(const Offset(6, 6));
    await mouse.moveTo(const Offset(5, 45));
    await tester.pump();
    expect(links, ['/next', null]);
    await mouse.removePointer();
  });

  testWidgets('resting on an element shows its title', (tester) async {
    await show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(150, 45));
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Go on'), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Go on'), findsOneWidget);
    await mouse.moveTo(const Offset(5, 45));
    await tester.pump();
    expect(find.text('Go on'), findsNothing);
    await mouse.removePointer();
  });
}
