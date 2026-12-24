import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/text/platform_monospace.dart';
import 'package:fluffy_svg/src/text/svg_font_families.dart';

/// The text engine's fonts, and on Linux fontconfig's generic families.
SvgSystemFonts? openSvgSystemFonts() => _EngineFonts(switch (Platform.isLinux) {
  true => _Fontconfig.open(),
  false => null,
});

/// Tells the families the text engine has by setting a line in each: a
/// family it lacks is set in its last-resort font, as a name no font has
/// is.
final class _EngineFonts implements SvgSystemFonts {
  _EngineFonts(this.fontconfig);

  final _Fontconfig? fontconfig;

  static const String _sample = 'Hamburgefonstiv 0123456789';
  static const String _absentFamily = 'fluffy-svg absent family';

  late final _Measure? _absent = _measure(_absentFamily);

  @override
  bool has(String family) {
    final absent = _absent;
    // Where no line can be set, every family is taken as it is.
    if (absent == null) return true;
    return switch (_measure(family)) {
      null => true,
      final measure => measure != absent,
    };
  }

  @override
  String? genericFamily(String generic) =>
      fontconfig?.familyOf(generic) ??
      switch (generic.toLowerCase()) {
        'monospace' => platformMonospace,
        _ => null,
      };

  /// A line of [_sample] and an empty line set in [family]: the empty line
  /// takes the family's own ascent and descent, so a family without the
  /// sample's characters, as a font of symbols, still tells itself apart.
  static _Measure? _measure(String family) {
    try {
      final style = ui.ParagraphStyle(fontFamily: family, fontSize: 32);
      const constraints = ui.ParagraphConstraints(width: double.infinity);
      final line = (ui.ParagraphBuilder(style)..addText(_sample)).build()
        ..layout(constraints);
      final empty = ui.ParagraphBuilder(style).build()..layout(constraints);
      final measure = (
        line.maxIntrinsicWidth,
        line.height,
        line.alphabeticBaseline,
        empty.height,
        empty.alphabeticBaseline,
      );
      line.dispose();
      empty.dispose();
      return measure;
    } on Object {
      return null;
    }
  }
}

typedef _Measure = (double, double, double, double, double);

typedef _PatternCreate = Pointer<Void> Function();
typedef _PatternAddString =
    int Function(Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>);
typedef _ConfigSubstitute = int Function(Pointer<Void>, Pointer<Void>, int);
typedef _PatternC = Void Function(Pointer<Void>);
typedef _Pattern = void Function(Pointer<Void>);
typedef _FontMatch =
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Int32>);
typedef _PatternGetString =
    int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Pointer<Uint8>>);
typedef _Malloc = Pointer<Void> Function(int);
typedef _Free = void Function(Pointer<Void>);

/// The fontconfig the Linux engine draws text with, already loaded in the
/// process: asked which family a generic family stands for, as Skia asks
/// it when the text engine is given the generic name.
final class _Fontconfig {
  _Fontconfig._(DynamicLibrary library)
    : _create = library.lookupFunction<_PatternCreate, _PatternCreate>(
        'FcPatternCreate',
      ),
      _addString = library
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>, Pointer<Uint8>),
            _PatternAddString
          >(
            'FcPatternAddString',
          ),
      _substitute = library
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Void>, Int32),
            _ConfigSubstitute
          >(
            'FcConfigSubstitute',
          ),
      _defaults = library.lookupFunction<_PatternC, _Pattern>(
        'FcDefaultSubstitute',
      ),
      _match = library.lookupFunction<_FontMatch, _FontMatch>('FcFontMatch'),
      _getString = library
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<Uint8>,
              Int32,
              Pointer<Pointer<Uint8>>,
            ),
            _PatternGetString
          >(
            'FcPatternGetString',
          ),
      _destroy = library.lookupFunction<_PatternC, _Pattern>(
        'FcPatternDestroy',
      ),
      _malloc = library.lookupFunction<Pointer<Void> Function(IntPtr), _Malloc>(
        'malloc',
      ),
      _free = library.lookupFunction<Void Function(Pointer<Void>), _Free>(
        'free',
      );

  /// The process's fontconfig, when the engine loaded one.
  static _Fontconfig? open() {
    try {
      final library = DynamicLibrary.process();
      if (!library.providesSymbol('FcFontMatch')) return null;
      return _Fontconfig._(library);
    } on Object {
      return null;
    }
  }

  final _PatternCreate _create;
  final _PatternAddString _addString;
  final _ConfigSubstitute _substitute;
  final _Pattern _defaults;
  final _FontMatch _match;
  final _PatternGetString _getString;
  final _Pattern _destroy;
  final _Malloc _malloc;
  final _Free _free;

  static const int _matchPattern = 0;
  static const int _resultMatch = 0;

  /// The family of the font fontconfig matches [name] with.
  String? familyOf(String name) {
    final family = _string('family');
    final value = _string(name);
    final result = _malloc(sizeOf<Int32>()).cast<Int32>();
    final answer = _malloc(sizeOf<Pointer<Uint8>>()).cast<Pointer<Uint8>>();
    final pattern = _create();
    try {
      _addString(pattern, family, value);
      _substitute(nullptr, pattern, _matchPattern);
      _defaults(pattern);
      final font = _match(nullptr, pattern, result);
      if (font == nullptr) return null;
      try {
        if (_getString(font, family, 0, answer) != _resultMatch) return null;
        return _read(answer.value);
      } finally {
        _destroy(font);
      }
    } finally {
      _destroy(pattern);
      _free(family.cast());
      _free(value.cast());
      _free(result.cast());
      _free(answer.cast());
    }
  }

  Pointer<Uint8> _string(String text) {
    final bytes = utf8.encode(text);
    final pointer = _malloc(bytes.length + 1).cast<Uint8>();
    pointer.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    return pointer;
  }

  static String _read(Pointer<Uint8> pointer) {
    var length = 0;
    while (pointer[length] != 0) {
      length++;
    }
    return utf8.decode(pointer.asTypedList(length));
  }
}
