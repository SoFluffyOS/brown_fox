import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _document(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(html);
  return document;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 300, height: 200, child: child),
  ),
);

String _rows(int count) => [
  for (var index = 0; index < count; index++)
    '<p id="r$index" style="margin:0">row $index ${'word ' * (index % 9)}</p>',
].join();

List<String> _boxes(FluffyDocument document) => [
  for (var node = 0; node < document.arena.length; node++)
    if (document.arena.isElement(node))
      '$node ${document.layout.borderBoxInDocument(node)}',
];

/// Lets [frames] frame intervals pass without a frame being drawn.
Future<void> _idle(WidgetTester tester, {int frames = 1}) async {
  for (var frame = 0; frame < frames; frame++) {
    await tester.binding.delayed(const Duration(milliseconds: 16));
  }
}

IdleLayout _idleOf(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderHtmlViewport>().single.idleLayout;

void main() {
  testWidgets('idle time lays the page out ahead of the view, then all of it', (
    tester,
  ) async {
    final document = _document(_rows(3000));
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final deferral = document.layout.deferral;
    expect(deferral.isComplete, isFalse);
    final first = deferral.laidOutTo;
    await _idle(tester);
    expect(deferral.laidOutTo, greaterThan(first));
    for (var frame = 0; frame < 400 && !deferral.isComplete; frame++) {
      await _idle(tester);
    }
    expect(deferral.isComplete, isTrue);
    final full = _document(_rows(3000))..pump(300, 200);
    expect(_boxes(document), _boxes(full));
    expect(controller.contentHeight, full.layout.documentHeight);
  });

  testWidgets('the first frame lays out the view and a little past it, idle '
      'time the margin, and a frame in between lays out nothing', (
    tester,
  ) async {
    final document = _document(_rows(3000));
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final deferral = document.layout.deferral;
    const view = 200.0;
    expect(
      deferral.laidOutTo,
      view + view * FluffyDocument.firstAheadScreens,
    );
    // A frame wanted before idle time ran keeps what the first one laid
    // out: the view is covered.
    final passes = document.layout.pass;
    document.notifyChanged();
    await tester.pump();
    expect(document.layout.pass, passes);
    await _idle(tester, frames: 3);
    expect(
      deferral.laidOutTo,
      greaterThanOrEqualTo(view + view * FluffyDocument.aheadScreens),
    );
  });

  testWidgets('a scroll after idle time lays nothing out', (tester) async {
    final document = _document(_rows(3000));
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final deferral = document.layout.deferral;
    for (var frame = 0; frame < 400 && !deferral.isComplete; frame++) {
      await _idle(tester);
    }
    final passes = document.layout.pass;
    for (var top = 0.0; top < 20000; top += 900) {
      controller.scrollTo(top);
      await tester.pump();
    }
    expect(document.layout.pass, passes);
  });

  testWidgets('slices stop at the budget of a frame and go on after it', (
    tester,
  ) async {
    final document = _document(_rows(20000));
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final idle = _idleOf(tester);
    final clock = Stopwatch()..start();
    await _idle(tester);
    final firstInterval = clock.elapsedMicroseconds;
    final afterOne = idle.slices;
    expect(afterOne, greaterThan(0));
    // One interval's slices end close to the budget, not with the page.
    expect(document.layout.deferral.isComplete, isFalse);
    expect(
      firstInterval,
      lessThan(IdleLayout.budget.inMicroseconds * 3 + 20000),
    );
    await _idle(tester);
    expect(idle.slices, greaterThan(afterOne));
  });

  testWidgets('a scroll hands the rest of the budget to its frame', (
    tester,
  ) async {
    final document = _document(_rows(20000));
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final idle = _idleOf(tester);
    controller.scrollTo(50);
    final before = idle.slices;
    await _idle(tester);
    expect(idle.slices, before);
    await tester.pump();
    await _idle(tester);
    expect(idle.slices, greaterThan(before));
  });

  testWidgets('idle layout stops once only a scroll box holds estimates', (
    tester,
  ) async {
    final document = _document(
      '<div style="height:150px;overflow:auto">${_rows(2000)}</div>'
      '${_rows(300)}',
    );
    final controller = HtmlViewportController();
    await tester.pumpWidget(
      _host(HtmlView(document: document, controller: controller)),
    );
    final idle = _idleOf(tester);
    for (var frame = 0; frame < 100; frame++) {
      await _idle(tester);
    }
    expect(document.layout.deferral.isComplete, isFalse);
    expect(document.hasEstimates, isFalse);
    final slices = idle.slices;
    await _idle(tester, frames: 20);
    expect(idle.slices, slices);
  });

  test('layoutAhead leaves a change waiting for its frame alone', () {
    final document = _document(_rows(3000));
    document.pump(300, 200, visibleBottom: 200);
    expect(document.hasEstimates, isTrue);
    document.arena.setAttribute(
      document.byId('r1'),
      document.arena.atoms.intern('style'),
      'height:40px',
    );
    final passes = document.layout.pass;
    expect(document.layoutAhead(2000), isNull);
    expect(document.layout.pass, passes);
    document.pump(300, 200, visibleBottom: 200);
    final reach = document.layout.deferral.laidOutTo;
    expect(document.layoutAhead(2000), isNotNull);
    expect(document.layout.deferral.laidOutTo, reach + 2000);
  });
}
