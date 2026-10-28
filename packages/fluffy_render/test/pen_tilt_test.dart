import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Pens implements ScriptHost {
  _Pens(this.atoms);

  final AtomTable atoms;
  final List<PointerData> seen = [];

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
    final data = event.pointer;
    if (data == null || event.currentTarget != event.target) return;
    if (atoms.resolve(event.type) == 'pointermove') seen.add(data);
  }
}

void main() {
  testWidgets('a pen reports its lean as tiltX and tiltY', (tester) async {
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..loadString('<div style="height:100px;width:100px"></div>');
    final pens = _Pens(document.arena.atoms);
    document.scripts = pens;
    document.arena.pointers.noteListener('pointermove');
    final arena = document.arena;
    for (var node = 0; node < arena.length; node++) {
      arena.stateFlags[node] |= StateFlags.hasListener;
    }
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 100,
            child: HtmlView(document: document),
          ),
        ),
      ),
    );
    Future<void> move(double tilt, double orientation) =>
        tester.sendEventToBinding(
          PointerHoverEvent(
            position: const Offset(20, 20),
            kind: PointerDeviceKind.stylus,
            tilt: tilt,
            orientation: orientation,
          ),
        );
    // Upright: no lean.
    await move(0, 0);
    // Leaning 45 degrees toward the right of the screen.
    await move(0.7853981633974483, 1.5707963267948966);
    // Leaning 45 degrees toward the bottom.
    await move(0.7853981633974483, 3.141592653589793);
    expect(
      [for (final data in pens.seen) (data.tiltX, data.tiltY)],
      [(0, 0), (45, 0), (0, 45)],
    );
  });
}
