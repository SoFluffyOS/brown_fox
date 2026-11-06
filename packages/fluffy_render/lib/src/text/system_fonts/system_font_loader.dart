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

  /// Whether [face] is loaded.
  bool isLoaded(SystemFontFace face) => _loaded.contains(_keyOf(face));

  /// Loads [face] as a face of its family's engine name; whether it is
  /// loaded.
  bool load(SystemFontFace face) {
    final key = _keyOf(face);
    if (_loaded.contains(key)) return true;
    if (_failed.contains(key)) return false;
    final (bytes, buffered) = _faceBytes(face);
    if (bytes == null) {
      _failed.add(key);
      return false;
    }
    try {
      _take(face, bytes);
    } finally {
      if (buffered) _buffers?.release(bytes);
    }
    return true;
  }

  void _take(SystemFontFace face, Uint8List bytes) {
    final key = _keyOf(face);
    _register(bytes, face.engineFamily);
    _loaded.add(key);
    _loadedBytes += bytes.length;
    final family = FontXHeight.keyOf(face.engineFamily);
    final upright = !face.bold && !face.italic;
    if (upright || !_xHeights.containsKey(family)) {
      if (FontXHeight.ofSfnt(bytes) case final ems?) _xHeights[family] = ems;
      if (FontUnderline.ofSfnt(bytes) case final ems?) {
        _underlines[family] = ems;
      }
    }
    if (upright || !_charWidths.containsKey(family)) {
      if (FontCharWidths.ofSfnt(bytes) case final widths?) {
        _charWidths[family] = widths;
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

  static String _keyOf(SystemFontFace face) => '${face.path}#${face.index}';

  static void _registerWithEngine(Uint8List bytes, String family) {
    unawaited(ui.loadFontFromList(bytes, fontFamily: family));
  }
}
