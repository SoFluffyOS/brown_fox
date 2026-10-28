import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _select =
    '<select id="s" style="display:block;width:120px;height:20px;'
    'font-size:10px">'
    '<option>One</option><option>Two</option>'
    '<option disabled>Off</option>'
    '<optgroup label="More"><option>Three</option></optgroup>'
    '<optgroup label="Gone" disabled><option>Four</option></optgroup>'
    '</select><div style="height:300px"></div>';

final class _Changes implements ScriptHost {
  _Changes(this.atoms);

  final AtomTable atoms;
  final List<String> names = [];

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
    final name = atoms.resolve(event.type);
    if (event.currentTarget == event.target &&
        (name == 'input' || name == 'change')) {
      names.add(name);
    }
  }
}

void main() {
  late FluffyDocument document;
  late InteractionController interaction;

  Future<_Changes> show(WidgetTester tester) async {
    document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.extraSheets.add(
      'html { font-size: 10px } body { margin: 0 } select:open { opacity: 0.5 }',
    );
    document.loadString(_select);
    final changes = _Changes(document.arena.atoms);
    document.scripts = changes;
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
              onInteraction: (controller) => interaction = controller,
            ),
          ),
        ),
      ),
    );
    for (var node = 0; node < document.arena.length; node++) {
      document.arena.stateFlags[node] |= StateFlags.hasListener;
    }
    return changes;
  }

  String chosen() => [
    for (final choice in interaction.selectChoices(document.byId('s')))
      if (choice.selected) choice.label,
  ].join();

  testWidgets('a click opens the choices and a click picks one', (
    tester,
  ) async {
    final changes = await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    expect(find.text('Two'), findsOneWidget);
    await tester.tap(find.text('Off'));
    await tester.pump();
    expect(chosen(), 'One');
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(chosen(), 'Two');
    expect(find.text('Three'), findsNothing);
    expect(changes.names, ['input', 'change']);
  });

  testWidgets('a select matches :open while its choices are showing', (
    tester,
  ) async {
    await show(tester);
    double opacity() => document.layout.style(document.byId('s')).opacity;
    expect(opacity(), 1);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    expect(opacity(), 0.5);
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(opacity(), 1);
  });

  testWidgets('a click outside or Escape closes without choosing', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    await tester.tapAt(const Offset(250, 180));
    await tester.pump();
    expect(find.text('Three'), findsNothing);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Three'), findsNothing);
    expect(chosen(), 'One');
  });

  testWidgets('arrows step a closed select past disabled choices', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(chosen(), 'Two');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(chosen(), 'Three');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(chosen(), 'Two');
  });

  testWidgets('in the open list the arrows move and Enter chooses', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(chosen(), 'Three');
    expect(find.text('Off'), findsNothing);
  });

  testWidgets('an optgroup shows its label over its indented options', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Gone'), findsOneWidget);
    final two = tester.getTopLeft(find.text('Two'));
    final more = tester.getTopLeft(find.text('More'));
    final three = tester.getTopLeft(find.text('Three'));
    expect(more.dy, lessThan(three.dy));
    expect(more.dx, two.dx);
    expect(three.dx, greaterThan(two.dx));
    await tester.tap(find.text('Four'));
    await tester.pump();
    expect(chosen(), 'One');
    await tester.tap(find.text('Three'));
    await tester.pump();
    expect(chosen(), 'Three');
  });

  testWidgets('arrows skip the options of a disabled optgroup', (
    tester,
  ) async {
    await show(tester);
    await tester.tapAt(const Offset(20, 10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    for (var step = 0; step < 4; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    expect(chosen(), 'Three');
  });
}
