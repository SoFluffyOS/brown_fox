import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/src/text/font_char_widths.dart';
import 'package:fluffy_render/src/text/font_underline.dart';
import 'package:fluffy_render/src/text/font_x_height.dart';
import 'package:fluffy_render/src/text/system_fonts/font_buffers.dart';
import 'package:fluffy_render/src/text/system_fonts/font_file.dart';
import 'package:fluffy_render/src/text/system_fonts/sfnt_collection.dart';
import 'package:fluffy_render/src/text/system_fonts/system_font_face.dart';

/// Reads a font file, or gives `null` when it cannot.
typedef FontFileReader = Uint8List? Function(String path);

/// Opens a font file to be read a piece at a time, or gives `null` when it
/// cannot.
typedef FontFileOpener = FontFile? Function(String path);

/// Gives the text engine the font [bytes] as a face of [family].
typedef FontRegistrar = void Function(Uint8List bytes, String family);

/// Loads installed faces into the text engine when a page first needs them,
/// each once for the whole process.
///
/// The text engine takes a font the moment it is handed over, so a face
/// loaded while a paragraph is built shapes that paragraph; nothing waits
/// for a later frame.
final class SystemFontLoader {
  /// Reads the faces through [open], which reads a face of a collection
  /// without the rest of the file, or through [read], which reads files
  /// whole. A face [open] reads goes into a buffer of [buffers] when they
  /// give one, handed back as soon as [register] returns: the text engine
  /// copies a font as it takes it, so nothing is left of the face beside
  /// the engine's copy.
  SystemFontLoader({
    FontFileReader? read,
    FontFileOpener? open,
    FontRegistrar? register,
    FontBuffers? buffers,
  }) : _read = read,
       _open = open,
       _register = register ?? _registerWithEngine,
       _buffers = buffers;

  final FontFileReader? _read;
  final FontFileOpener? _open;
  final FontRegistrar _register;
  final FontBuffers? _buffers;
  final Set<String> _loaded = {};
  final Set<String> _failed = {};
  final Map<String, double> _xHeights = {};
  final Map<String, double> _underlines = {};
  final Map<String, CharWidths> _charWidths = {};

  /// How many bytes of font the text engine was given.
  int get loadedBytes => _loadedBytes;
  var _loadedBytes = 0;

  /// How many faces were loaded.
  int get loadedFaces => _loaded.length;

  /// Whether [face] is loaded as a face of its family's engine name.
  bool isLoaded(SystemFontFace face) =>
      _loaded.contains(_keyOf(face, face.engineFamily));

  /// The engine names a family a page names has its bold or italic faces
  /// under.
  final Set<String> _styledNames = {};

  /// The engine names fallback faces are loaded under, each upright face
  /// alone, by the engine name of their family.
  final Map<String, String> _fallbackNames = {};

  /// The engine name the faces of the system [family], which a page names
  /// or a generic family stands for, are loaded under: their family's, or
  /// another when a fallback face of the family is alone under that one, as
  /// the bold face would draw bold fallback text where Chrome emboldens the
  /// upright face.
  /// A family with bold or italic faces, [styled], keeps fallback faces
  /// from that name from the moment it is named, before its faces load.
  String namedFamilyOf(String family, {required bool styled}) {
    final name = SystemFontFace.engineFamilyOf(family);
    final named = _namedNames[name] ??= switch (_fallbackNames[name] == name) {
      true => '$name$_namedSuffix',
      false => name,
    };
    if (styled) _styledNames.add(named);
    return named;
  }

  /// The engine names the faces of a family a page names are loaded under,
  /// by the engine name of the family, decided once for the process.
  final Map<String, String> _namedNames = {};

  /// The engine name the fallback [face] is loaded under: its family's, or
  /// another when the family's bold or italic faces are under that one.
  String fallbackNameOf(SystemFontFace face) {
    final name = face.engineFamily;
    return _fallbackNames[name] ??= switch (_styledNames.contains(name)) {
      true => '$name$_fallbackSuffix',
      false => name,
    };
  }

  static const String _namedSuffix = '~named';
  static const String _fallbackSuffix = '~fallback';

  /// Loads [face] as a face of [family], an engine name, its family's when
  /// none is given; whether it is loaded.
  bool load(SystemFontFace face, {String? family}) {
    final name = family ?? face.engineFamily;
    final key = _keyOf(face, name);
    if (_loaded.contains(key)) return true;
    if (_failed.contains(key)) return false;
    final (bytes, buffered) = _faceBytes(face);
    if (bytes == null) {
      _failed.add(key);
      return false;
    }
    try {
      _take(face, bytes, name, key);
    } finally {
      if (buffered) _buffers?.release(bytes);
    }
    return true;
  }

  void _take(SystemFontFace face, Uint8List bytes, String name, String key) {
    _register(bytes, name);
    _loaded.add(key);
    _loadedBytes += bytes.length;
    final upright = !face.bold && !face.italic;
    if (!upright) _styledNames.add(name);
    final metrics = FontXHeight.keyOf(name);
    if (upright || !_xHeights.containsKey(metrics)) {
      if (FontXHeight.ofSfnt(bytes) case final ems?) _xHeights[metrics] = ems;
      if (FontUnderline.ofSfnt(bytes) case final ems?) {
        _underlines[metrics] = ems;
      }
    }
    if (upright || !_charWidths.containsKey(metrics)) {
      if (FontCharWidths.ofSfnt(bytes) case final widths?) {
        _charWidths[metrics] = widths;
      }
    }
  }

  /// The x-height, in ems, read from the loaded face of [family].
  double? xHeightOf(String family) => _xHeights[FontXHeight.keyOf(family)];

  /// The underline thickness, in ems, read from the loaded face of
  /// [family].
  double? underlineOf(String family) => _underlines[FontXHeight.keyOf(family)];

  /// The average and widest character, in ems, read from the loaded face of
  /// [family].
  CharWidths? charWidthsOf(String family) =>
      _charWidths[FontCharWidths.keyOf(family)];

  /// The bytes of [face], and whether they are in a buffer of [_buffers].
  (Uint8List?, bool) _faceBytes(SystemFontFace face) {
    if (_open case final open?) {
      final file = open(face.path);
      if (file == null) return (null, false);
      try {
        return (SfntCollection.read(file, face.index, buffers: _buffers), true);
      } finally {
        file.close();
      }
    }
    return switch (_read?.call(face.path)) {
      null => (null, false),
      final file => (SfntCollection.face(file, face.index), false),
    };
  }

  static String _keyOf(SystemFontFace face, String family) =>
      '${face.path}#${face.index}@$family';

  static void _registerWithEngine(Uint8List bytes, String family) {
    unawaited(ui.loadFontFromList(bytes, fontFamily: family));
  }
}
