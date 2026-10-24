import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Display implements ScriptHost, DisplayHost {
  final List<double> ratios = [];

  @override
  void setDevicePixelRatio(double ratio) => ratios.add(ratio);

  @override
  bool get needsFrame => false;

  @override
  void tick(Duration now) {}

  @override
  void dispose() {}

  @override
  void invokeListeners(DomEvent event) {}

  @override
  void invokeWindowListeners(DomEvent event) {}
}

void main() {
  testWidgets('scripts hear the screen density, zoom included', (
    tester,
  ) async {
    final document = FluffyDocument(fonts: FontResolver());
    document.loadString('<p>x</p>');
    final display = _Display();
    document.scripts = display;
    final view = HtmlViewportController();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 2),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: HtmlView(document: document, controller: view),
        ),
      ),
    );
    expect(display.ratios.last, 2);
    view.zoom = 1.5;
    await tester.pump();
    expect(display.ratios.last, 3);
  });
}
