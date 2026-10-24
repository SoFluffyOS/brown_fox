import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:lumide_html_preview/src/canvas/canvas_objects.dart';
import 'package:lumide_html_preview/src/canvas/canvas_path_api.dart';
import 'package:lumide_html_preview/src/canvas/canvas_surface.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';

/// What `OffscreenCanvas` needs from the 2D backend that owns the contexts.
abstract interface class OffscreenHost {
  ScriptRuntime get runtime;

  /// A new 2D context over [surface], whose `canvas` is [canvasObject].
  CanvasContext newContext(CanvasSurface surface, Object canvasObject);

  /// The straight RGBA pixels drawn on [surface] so far.
  Uint8List pixelsOf(CanvasSurface surface);

  /// Gives the backend a surface to free when it is disposed.
  void adopt(CanvasSurface surface);
}

/// `OffscreenCanvas`: a canvas with no element, drawn through the same 2D
/// context as `<canvas>`, readable as a Blob or an `ImageBitmap`.
final class OffscreenCanvasApi {
  OffscreenCanvasApi(this.host);

  final OffscreenHost host;

  Interpreter get _vm => host.runtime.vm;

  late final JsObject proto;

  /// Offscreen surfaces have no element, so they carry no node.
  static const int _noNode = DocumentArena.noNode;

  static const int _largest = 16384;

  void install() {
    proto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    proto.put('@@toStringTag', 'OffscreenCanvas');
    OffscreenCanvasObject self(Object? value) {
      if (value is OffscreenCanvasObject) return value;
      _vm.throwError('TypeError', 'Illegal invocation');
    }

    int size(Object? value, String what) {
      final number = _vm.toNumber(value).toDouble();
      if (number.isNaN) return 0;
      if (number.isInfinite || number < 0 || number > 4294967295) {
        _vm.throwError(
          'TypeError',
          "Failed to construct 'OffscreenCanvas': Value is outside the 'unsigned long' value range for $what.",
        );
      }
      return number.truncate();
    }

    _vm.defineConstructor(
      'OffscreenCanvas',
      proto,
      (_, _) => _vm.throwError(
        'TypeError',
        "Failed to construct 'OffscreenCanvas': Please use the 'new' operator.",
      ),
      (args, target) {
        if (args.length < 2) {
          _vm.throwError(
            'TypeError',
            "Failed to construct 'OffscreenCanvas': 2 arguments required, but only ${args.length} present.",
          );
        }
        final width = size(argOf(args, 0), 'width');
        final height = size(argOf(args, 1), 'height');
        final surface = CanvasSurface(_noNode)
          ..resize(math.min(width, _largest), math.min(height, _largest));
        host.adopt(surface);
        return OffscreenCanvasObject(
          _vm.prototypeFor(target, proto),
          surface,
        );
      },
      arity: 2,
    );
    _vm.accessor(
      proto,
      'width',
      (thisValue, _) => self(thisValue).surface.bufferWidth,
      (thisValue, args) {
        final canvas = self(thisValue);
        _resize(
          canvas,
          size(argOf(args, 0), 'width'),
          canvas.surface.bufferHeight,
        );
        return undefined;
      },
    );
    _vm.accessor(
      proto,
      'height',
      (thisValue, _) => self(thisValue).surface.bufferHeight,
      (thisValue, args) {
        final canvas = self(thisValue);
        _resize(
          canvas,
          canvas.surface.bufferWidth,
          size(argOf(args, 0), 'height'),
        );
        return undefined;
      },
    );
    _vm.method(proto, 'getContext', (thisValue, args) {
      final canvas = self(thisValue);
      final type = _vm.toStringValue(argOf(args, 0));
      if (type != '2d') return null;
      return canvas.context ??= host.newContext(canvas.surface, canvas);
    }, arity: 1);
    _vm.method(proto, 'convertToBlob', (thisValue, args) {
      final canvas = self(thisValue);
      final promise = _vm.newPromise();
      final surface = canvas.surface;
      if (surface.bufferWidth == 0 || surface.bufferHeight == 0) {
        _vm.rejectPromise(
          promise,
          _vm.makeError(
            'InvalidStateError',
            "Failed to execute 'convertToBlob' on 'OffscreenCanvas': The size of the canvas is zero.",
          ),
        );
        return promise;
      }
      final bytes = encodePng(
        host.pixelsOf(surface),
        surface.bufferWidth,
        surface.bufferHeight,
      );
      _vm.resolvePromise(
        promise,
        host.runtime.network.data.newBlob(bytes, 'image/png'),
      );
      return promise;
    });
    _vm.method(proto, 'transferToImageBitmap', (thisValue, _) {
      final canvas = self(thisValue);
      final surface = canvas.surface;
      if (surface.bufferWidth == 0 || surface.bufferHeight == 0) {
        _vm.throwError(
          'InvalidStateError',
          "Failed to execute 'transferToImageBitmap' on 'OffscreenCanvas': The size of the canvas is zero.",
        );
      }
      final bitmap = host.runtime.imageBitmaps.make(
        surface.bufferWidth,
        surface.bufferHeight,
        host.pixelsOf(surface),
      );
      surface.clear(const []);
      return bitmap;
    });
  }

  /// Setting a dimension resizes the buffer, wipes it and resets the
  /// context, as it does on an element.
  void _resize(OffscreenCanvasObject canvas, int width, int height) {
    canvas.surface.resize(
      math.min(width, _largest),
      math.min(height, _largest),
    );
    final context = canvas.context;
    if (context == null) return;
    context.stack
      ..clear()
      ..add(CanvasState());
    context.shape.reset();
  }
}
