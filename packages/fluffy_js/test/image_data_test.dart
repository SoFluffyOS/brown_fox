import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('ImageData', () {
    test('exists without a canvas and builds blank images', () {
      expect(
        eval('''
          const d = new ImageData(2, 3);
          result = [typeof ImageData, d.width, d.height, d.data.length, d.data instanceof Uint8ClampedArray, d.colorSpace, Object.prototype.toString.call(d)].join();
        '''),
        "'function,2,3,24,true,srgb,[object ImageData]'",
      );
    });

    test('wraps an existing Uint8ClampedArray', () {
      expect(
        eval('''
          const raw = new Uint8ClampedArray([1, 2, 3, 4, 5, 6, 7, 8]);
          const d = new ImageData(raw, 2);
          raw[0] = 200;
          result = [d.width, d.height, d.data[0], d.data === raw].join();
        '''),
        "'2,1,200,true'",
      );
    });

    test('rejects bad sizes with DOMException names', () {
      expect(
        eval('''
          const out = [];
          try { new ImageData(0, 5) } catch (e) { out.push(e.name, e instanceof DOMException) }
          try { new ImageData(new Uint8ClampedArray(7), 1) } catch (e) { out.push(e.name) }
          try { new ImageData(new Uint8Array(8), 1) } catch (e) { out.push(e.name) }
          try { ImageData(1, 1) } catch (e) { out.push(e.name) }
          result = out.join();
        '''),
        "'IndexSizeError,true,InvalidStateError,TypeError,TypeError'",
      );
    });

    test('hosts can fill its bytes', () {
      final dom = DomHarness('<html></html>');
      final image = dom.run('result = new ImageData(1, 1)');
      expect(image, isA<ImageDataObject>());
      (image as ImageDataObject).bytes.setAll(0, [9, 8, 7, 6]);
      expect(image.data.length, 4);
      expect(dom.runtime.imageData.fromBytes(image.bytes, 1, 1).width, 1);
    });
  });
}
