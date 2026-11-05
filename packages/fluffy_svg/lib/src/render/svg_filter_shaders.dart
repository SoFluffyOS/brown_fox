import 'dart:async';
import 'dart:ui' as ui;

/// The fragment shaders of the filter primitives that work pixel by pixel
/// (`feTurbulence`, the lighting primitives, `feMorphology`,
/// `feConvolveMatrix`, `feDisplacementMap`, the tables of
/// `feComponentTransfer` and `feComposite`'s arithmetic), ported from the Skia code
/// Chrome draws them with.
///
/// They load once for the process, asynchronously; a primitive drawn before
/// passes its input through, and the drawing asks to be told when they
/// arrive (see [whenLoaded]) so it can be drawn again.
abstract final class SvgFilterShaders {
  static const List<String> names = [
    'arithmetic',
    'convolve',
    'displacement',
    'lighting',
    'morphology',
    'transfer',
    'turbulence',
  ];

  static final Map<String, ui.FragmentProgram> _programs = {};
  static Future<void>? _loading;
  static var _failed = false;
  static final List<void Function()> _waiting = [];

  /// Whether every shader is ready.
  static bool get isLoaded => _programs.length == names.length;

  /// Loads the shaders, once; completes when they are ready or cannot be
  /// had (as where the package's assets are not bundled).
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    for (final name in names) {
      final program =
          await _program('packages/fluffy_svg/shaders/$name.frag') ??
          await _program('shaders/$name.frag');
      if (program == null) {
        _failed = true;
        break;
      }
      _programs[name] = program;
    }
    final waiting = List.of(_waiting);
    _waiting.clear();
    if (!isLoaded) return;
    for (final callback in waiting) {
      callback();
    }
  }

  static Future<ui.FragmentProgram?> _program(String key) async {
    try {
      return await ui.FragmentProgram.fromAsset(key);
    } on Object {
      return null;
    }
  }

  /// A new shader of the program [name], or `null` while the programs load
  /// (which this starts).
  static ui.FragmentShader? shader(String name) {
    final program = _programs[name];
    if (program != null) return program.fragmentShader();
    unawaited(load());
    return null;
  }

  /// Calls [callback] once when the shaders arrive; never when they are
  /// loaded already or cannot be had.
  static void whenLoaded(void Function() callback) {
    if (isLoaded || _failed) return;
    unawaited(load());
    _waiting.add(callback);
  }
}
