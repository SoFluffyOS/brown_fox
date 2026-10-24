import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  group('canvas hooks', () {
    test('toDataURL asks the host and falls back to an empty image', () {
      final dom = DomHarness(
        '<html><body><canvas id="c" width="2" height="2"></canvas></body></html>',
      );
      expect(
        dom.show('result = document.getElementById("c").toDataURL()'),
        "'data:image/png;base64,'",
      );
      final asked = <String>[];
      dom.runtime.onCanvasDataUrl = (node, type) {
        asked.add(type);
        return 'data:image/png;base64,AAAA';
      };
      expect(
        dom.show(
          'result = document.getElementById("c").toDataURL("image/webp")',
        ),
        "'data:image/png;base64,AAAA'",
      );
      expect(asked, ['image/webp']);
    });

    test('typed arrays and DOMMatrix are visible to hosts', () {
      final dom = DomHarness('<html><body></body></html>');
      final array = dom.run('result = new Uint8ClampedArray(4)');
      expect(array, isA<JsTypedArray>());
      expect((array as JsTypedArray).kind, TypedKind.uint8Clamped);
      expect(
        dom.run('result = new DOMMatrix([1, 0, 0, 1, 5, 6])'),
        isA<JsDomMatrix>(),
      );
    });
  });
}
