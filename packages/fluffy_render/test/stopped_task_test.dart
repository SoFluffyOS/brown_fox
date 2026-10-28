import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A script engine whose task can be held stopped half-way, as a runtime
/// whose time slice ran out is between two turns of the event loop.
final class _StoppedHost implements ScriptHost, EventPathHost, TaskHost {
  _StoppedHost(this.atoms);

  final AtomTable atoms;
  final List<String> events = [];
  final List<void Function()> _waiting = [];
  var stopped = false;

  /// The task is done: what waited for it runs, in order.
  void finish() {
    stopped = false;
    final waiting = List.of(_waiting);
    _waiting.clear();
    for (final action in waiting) {
      action();
    }
  }

  @override
  bool get isBusy => stopped;

  @override
  void whenIdle(void Function() action) {
    if (!stopped) {
      action();
      return;
    }
    _waiting.add(action);
  }

  @override
  void dispatchEvent(DomEvent event) => events.add(atoms.resolve(event.type));

  @override
  void invokeListeners(DomEvent event) => dispatchEvent(event);

  @override
  void invokeWindowListeners(DomEvent event) => dispatchEvent(event);

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}
}

void main() {
  group('while a script task is stopped half-way', () {
    test('a change to the tree shows once the task is done', () {
      final doc = layoutHtml(
        '<p id="p" style="margin:0;height:20px">one</p>',
      );
      final host = _StoppedHost(doc.arena.atoms);
      doc.scripts = host;
      final before = doc.changeCount;
      var told = 0;
      doc.addListener(() => told++);
      host.stopped = true;
      expect(doc.isTaskStopped, isTrue);
      doc.notifyChanged();
      doc.notifyChanged();
      expect(doc.changeCount, before);
      expect(told, 0);
      host.finish();
      expect(doc.changeCount, before + 1);
      expect(told, 1);
    });

    test('a frame keeps the layout it had before the task', () {
      final doc = layoutHtml(
        '<div id="a" class="row"></div><div id="b">after</div>',
        css: '.row { height: 30px } .tall { height: 80px }',
        width: 300,
      );
      final host = _StoppedHost(doc.arena.atoms);
      doc.scripts = host;
      host.stopped = true;
      final classAtom = doc.arena.atoms.intern('class');
      doc.arena.setAttribute(doc.byId('a'), classAtom, 'row tall');
      doc.pump(300, 600);
      expect(doc.boxOf('a').height, 30);
      host.finish();
      doc.pump(300, 600);
      expect(doc.boxOf('a').height, 80);
    });

    test('a press and the moves after it wait for the task, in order', () {
      final doc = layoutHtml(
        '<div id="b" style="height:40px"></div>',
      );
      final host = _StoppedHost(doc.arena.atoms);
      doc.scripts = host;
      final controller = InteractionController(doc);
      host.stopped = true;
      controller.pointerDown(5, 5, 0);
      controller.pointerMove(6, 6, 0);
      controller.pointerUp(6, 6, 0);
      expect(host.events, isEmpty);
      host.finish();
      expect(host.events, [
        'mousedown',
        'mouseover',
        'mouseenter',
        'mouseenter',
        'mouseenter',
        'mousemove',
        'mouseup',
        'click',
      ]);
    });

    testWidgets('a scroll past what is laid out lays out nothing until the '
        'task is done', (tester) async {
      final rows = [
        for (var index = 0; index < 400; index++)
          '<p id="r$index" style="margin:0;height:20px">row $index</p>',
      ].join();
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString(rows);
      final host = _StoppedHost(document.arena.atoms);
      document.scripts = host;
      final controller = HtmlViewportController();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: HtmlView(document: document, controller: controller),
            ),
          ),
        ),
      );
      host.stopped = true;
      final passes = document.layout.pass;
      final styled = document.styles.stats.nodesStyled;
      for (var top = 0.0; top <= 6000; top += 600) {
        controller.scrollTo(top);
        await tester.pump();
      }
      expect(document.layout.pass, passes);
      expect(document.styles.stats.nodesStyled, styled);
      expect(document.layout.deferral.isDeferred(document.byId('r300')), true);
      host.finish();
      controller.scrollTo(5990);
      await tester.pump();
      expect(document.layout.deferral.isDeferred(document.byId('r300')), false);
    });
  });
}
