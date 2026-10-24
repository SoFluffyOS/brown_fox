import 'dart:typed_data';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

/// Runs [body] in an async function and returns what it stored in `result`.
DomHarness run(String body) {
  final dom = DomHarness('<html></html>');
  dom.runtime.runScript(
    'const px = [255,0,0,255, 0,255,0,255, 0,0,255,255, 9,9,9,9];'
    'const src = new ImageData(new Uint8ClampedArray(px), 2);'
    '(async () => { $body })().then(v => { result = v }, e => { result = "ERR " + e.name });',
  );
  for (var step = 0; step < 10; step++) {
    dom.advance(10);
  }
  return dom;
}

void main() {
  group('createImageBitmap', () {
    test('copies ImageData into a bitmap that scripts can close', () {
      final dom = run('''
        const b = await createImageBitmap(src);
        const open = [b.width, b.height];
        b.close();
        return [typeof ImageBitmap, b instanceof ImageBitmap, open.join('x'), b.width, Object.prototype.toString.call(b)].join();
      ''');
      expect(
        dom.show('result'),
        "'function,true,2x2,0,[object ImageBitmap]'",
      );
    });

    test('crops with a source rectangle', () {
      final dom = run('''
        const b = await createImageBitmap(src, 1, 0, 1, 2);
        return [b.width, b.height].join('x');
      ''');
      expect(dom.show('result'), "'1x2'");
      final bitmap = dom.run('createImageBitmap(src, 1, 0, 1, 2)');
      expect(bitmap, isNotNull);
    });

    test('hosts read the pixels of a flipped, scaled bitmap', () {
      final dom = DomHarness('<html></html>');
      dom.runtime.runScript(
        'const src = new ImageData(new Uint8ClampedArray([1,2,3,4, 5,6,7,8]), 1);'
        'createImageBitmap(src, { imageOrientation: "flipY" }).then(b => { result = b });',
      );
      for (var step = 0; step < 5; step++) {
        dom.advance(10);
      }
      final bitmap = dom.vm.globalObject.lookup('result');
      expect(bitmap, isA<ImageBitmapObject>());
      expect((bitmap as ImageBitmapObject).rgba, [5, 6, 7, 8, 1, 2, 3, 4]);
    });

    test('nearest-neighbour resizing repeats pixels', () {
      final dom = DomHarness('<html></html>');
      dom.runtime.runScript(
        'const src = new ImageData(new Uint8ClampedArray([10,0,0,255, 20,0,0,255]), 2);'
        'createImageBitmap(src, { resizeWidth: 4, resizeHeight: 1, resizeQuality: "pixelated" }).then(b => { result = b });',
      );
      for (var step = 0; step < 5; step++) {
        dom.advance(10);
      }
      final bitmap = dom.vm.globalObject.lookup('result') as ImageBitmapObject;
      expect(
        [for (var i = 0; i < 16; i += 4) bitmap.rgba?[i]],
        [10, 10, 20, 20],
      );
    });

    test('an unknown source rejects until a host reader supplies pixels', () async {
      final dom = DomHarness('<html></html>');
      dom.runtime.runScript(
        'createImageBitmap({}).then(() => { result = "ok" }, e => { result = e.name });',
      );
      for (var step = 0; step < 5; step++) {
        dom.advance(10);
      }
      expect(dom.show('result'), "'TypeError'");
      dom.runtime.imageBitmaps.reader = (source) => Future.value(
        ImageBitmapPixels(1, 1, Uint8List.fromList([1, 2, 3, 4])),
      );
      dom.runtime.runScript(
        'createImageBitmap({}).then(b => { result = [b.width, b.height].join("x") });',
      );
      // Decoding finishes on the Dart event loop, so give it a turn.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      dom.advance(10);
      expect(dom.show('result'), "'1x1'");
    });
  });
}
