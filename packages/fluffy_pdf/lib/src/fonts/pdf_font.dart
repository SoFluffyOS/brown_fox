import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/fonts/cff.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/fonts/cmap.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/fonts/truetype.dart';
import 'package:fluffy_pdf/src/fonts/type1.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Finds a font to use in place of one the file does not embed. Returns null
/// when there is none yet.
typedef FontSubstitute = FontProgram? Function(StandardFont font);

/// Finds the maps of a character collection. Returns null when they are not
/// there yet.
typedef MapLookup = CharacterMaps? Function(CharacterCollection collection);

/// The glyphs of a string, reused between strings so showing text allocates
/// nothing.
final class ShownGlyphs {
  int length = 0;
  Int32List codes = Int32List(256);
  Int32List glyphs = Int32List(256);

  /// How far each glyph moves on, in thousandths of an em.
  Float64List widths = Float64List(256);

  /// For vertical text three numbers per glyph, in thousandths of an em: how
  /// far it moves on, and where its vertical origin is from the usual one.
  Float64List verticals = Float64List(0);

  /// Whether each code is a single byte 32, which word spacing applies to.
  Uint8List spaces = Uint8List(256);

  void reserve(int count) {
    if (count <= codes.length) return;
    codes = Int32List(count);
    glyphs = Int32List(count);
    widths = Float64List(count);
    spaces = Uint8List(count);
  }
}

/// A font as a page refers to it.
final class PdfFont {
  PdfFont._(this.id, this.dict, this._maps);

  /// Reads the font [dict]. [id] tells it apart from the others.
  factory PdfFont(
    int id,
    PdfDict dict,
    FontSubstitute substitute,
    MapLookup maps,
  ) {
    final font = PdfFont._(id, dict, maps);
    switch (dict.name('Subtype')) {
      case 'Type0':
        font._readComposite(substitute);
      case 'Type3':
        font._readType3();
      default:
        font._readSimple(substitute);
    }
    return font;
  }

  final int id;
  final PdfDict dict;
  final MapLookup _maps;

  /// Whether a map is missing, without which codes mean nothing.
  bool isWaiting = false;

  /// Whose identifiers the codes stand for, if that is known.
  CharacterCollection? collection;

  /// The outlines, or null for Type 3 fonts and for text that is left to the
  /// fonts of the system.
  FontProgram? program;

  /// The standard font this one was replaced with, if it is not embedded.
  StandardFont? replaced;

  bool isType3 = false;

  /// Whether codes may have several bytes.
  bool get isComposite => _codes != null;
  bool isVertical = false;

  /// From glyph space to text space, for Type 3 fonts.
  List<double> matrix = const [0.001, 0, 0, 0.001, 0, 0];

  CMap? _codes;

  /// Only read for text that is selected, searched or left to the system.
  late final CMap? _toUnicode = switch (dict['ToUnicode']) {
    final PdfStream stream => CMap.parse(stream),
    PdfName() => CMap.unicode,
    _ => null,
  };
  final Int32List _glyphs = Int32List(256);
  final Float64List _widths = Float64List(256);
  final List<String> _names = List.filled(256, '');
  final Map<int, double> _cidWidths = {};
  double _defaultWidth = 1000;

  /// How far a glyph of vertical text moves on, and how far above the usual
  /// origin its vertical one is, unless [_verticals] says otherwise.
  double _moveDown = -1000;
  double _originY = 880;
  final Map<int, (double, double, double)> _verticals = {};
  Uint8List? _cidToGlyph;
  bool _isCidKeyed = false;

  /// Whether codes of one byte have their widths in [_widths].
  bool _usesByteWidths = false;

  /// Whether the codes are the numbers of glyphs in a font that is not there.
  bool _isNumbered = false;

  late final Map<int, String> _numbered = glyphsOfFont(name);

  static final RegExp _subset = RegExp(r'^[A-Z]{6}\+');

  /// The name of the font without the tag of a subset.
  String get name => (dict.name('BaseFont') ?? '').replaceFirst(_subset, '');

  static FontProgram? _embedded(PdfDict? descriptor) {
    if (descriptor == null) return null;
    final stream =
        descriptor.stream('FontFile3') ??
        descriptor.stream('FontFile2') ??
        descriptor.stream('FontFile');
    if (stream == null) return null;
    final length = stream.dict.integer('Length1') ?? 0;
    final bytes = decodeStream(stream, sizeHint: length + 300).bytes;
    if (bytes.length < 4) return null;
    // Files name the wrong kind often enough to look at the bytes instead.
    final isSfnt =
        (bytes[0] == 0 && bytes[1] == 1) ||
        const {'true', 'OTTO', 'ttcf', 'typ1'}.contains(
          String.fromCharCodes(bytes, 0, 4),
        );
    if (isSfnt) return TrueTypeFont.parse(bytes);
    if (bytes[0] == 1 && bytes[1] == 0) return CffFont.parse(bytes);
    return Type1Font.parse(bytes) ?? CffFont.parse(bytes);
  }

  void _readSimple(FontSubstitute substitute) {
    final descriptor = dict.dict('FontDescriptor');
    final flags = descriptor?.integer('Flags') ?? 0;
    program = _embedded(descriptor);
    final standard = standardFontFor(name, flags);
    if (program == null && _chineseNames.any(name.startsWith)) {
      _readChinese(standard, descriptor);
      return;
    }
    if (program == null) {
      replaced = standard;
      program = substitute(standard);
    }
    _readEncoding(standard, isSymbolic: flags & 4 != 0);
    _readWidths(standard, descriptor);
    if (program case final found?) {
      _mapGlyphs(found, isSymbolic: flags & 4 != 0);
    }
    // A damaged font may have no glyph for any code.
    if (replaced != null || program == null || _glyphs.any((g) => g != 0)) {
      return;
    }
    final other = substitute(standard);
    replaced = standard;
    program = other;
    _readEncoding(standard, isSymbolic: false);
    if (other != null) _mapGlyphs(other, isSymbolic: false);
  }

  /// The names of common Chinese fonts in GBK, read as Latin letters. Files
  /// of old programs use them as if the letters were single bytes.
  static const List<String> _chineseNames = [
    '\u00CB\u00CE\u00CC\u00E5', // SimSun
    '\u00D0\u00C2\u00CB\u00CE', // NSimSun
    '\u00BA\u00DA\u00CC\u00E5', // SimHei
    '\u00BF\u00AC\u00CC\u00E5', // KaiTi
    '\u00B7\u00C2\u00CB\u00CE', // FangSong
    '\u00C1\u00A5\u00CA\u00E9', // LiSu
    '\u00D3\u00D7\u00D4\u00B2', // YouYuan
  ];

  void _readChinese(StandardFont standard, PdfDict? descriptor) {
    replaced = standard;
    collection = CharacterCollection.gb1;
    _codes = _predefined('GBK-EUC-H');
    _readWidths(standard, descriptor);
    _usesByteWidths = true;
  }

  /// The predefined map [name], or null.
  CMap? _predefined(String name) {
    final collection = CharacterCollection.ofMap(name);
    if (collection == null) return null;
    final maps = _maps(collection);
    if (maps == null) isWaiting = true;
    return maps?.map(collection, name);
  }

  void _readEncoding(StandardFont standard, {required bool isSymbolic}) {
    final encoding = dict['Encoding'];
    final baseName = switch (encoding) {
      PdfName(:final value) => value,
      final PdfDict value => value.name('BaseEncoding'),
      _ => null,
    };
    final embedded = replaced == null;
    var base = switch (baseName) {
      'WinAnsiEncoding' => winAnsiEncoding,
      'MacRomanEncoding' => macRomanEncoding,
      'MacExpertEncoding' => macExpertEncoding,
      'StandardEncoding' => standardEncoding,
      _ => null,
    };
    if (!embedded && standard.family == StandardFamily.symbol) {
      base = symbolEncoding;
    }
    if (!embedded && standard.family == StandardFamily.dingbats) {
      base = dingbatEncoding;
    }
    if (base == null && embedded) {
      if (program case Type1Font(:final builtInEncoding?)) {
        base = builtInEncoding;
      }
    }
    // A symbolic font without names is looked up by code instead.
    if (base == null && !(embedded && isSymbolic && program is TrueTypeFont)) {
      // An embedded font brings its own.
      if (!(embedded && program is CffFont)) base = standardEncoding;
    }
    if (base != null) _names.setAll(0, base);
    if (encoding is! PdfDict) return;
    var code = 0;
    for (final item in encoding.array('Differences') ?? const <Object?>[]) {
      if (item is num) code = item.toInt();
      if (item is PdfName && code >= 0 && code < 256) {
        _names[code++] = switch (item.value) {
          '.notdef' => '',
          final value => value,
        };
      }
    }
  }

  void _readWidths(StandardFont standard, PdfDict? descriptor) {
    final widths = dict.array('Widths');
    final first = dict.integer('FirstChar') ?? 0;
    final missing = descriptor?.number('MissingWidth') ?? 0;
    for (var code = 0; code < 256; code++) {
      final index = code - first;
      if (widths != null && index >= 0 && index < widths.length) {
        final width = widths[index];
        if (width is num) _widths[code] = width.toDouble();
        continue;
      }
      if (widths != null) {
        _widths[code] = missing;
        continue;
      }
      final name = switch (_names[code]) {
        '' when code == 32 => 'space',
        final name => name,
      };
      _widths[code] =
          standardWidth(standard, name) ??
          standardWidth(standard, _sameNames[name] ?? '') ??
          missing;
    }
  }

  void _mapGlyphs(FontProgram program, {required bool isSymbolic}) {
    for (var code = 0; code < 256; code++) {
      _glyphs[code] = switch (program) {
        final TrueTypeFont font when font.cff == null => _trueTypeGlyph(
          font,
          code,
          isSymbolic,
        ),
        final CffFont font when _names[code].isEmpty =>
          font.builtInEncoding[code],
        final CffFont font when font.isCid => code,
        TrueTypeFont(:final cff?) when _names[code].isEmpty =>
          cff.builtInEncoding[code],
        _ => _named(program, _names[code]),
      };
    }
  }

  /// Names of letters that look like others, which fonts may have instead.
  static const Map<String, String> _sameNames = {
    'nbspace': 'space',
    'nonbreakingspace': 'space',
    'uni00A0': 'space',
    'sfthyphen': 'hyphen',
    'softhyphen': 'hyphen',
    'uni00AD': 'hyphen',
    'Delta': 'increment',
    'Omega': 'Ohm',
    'mu': 'uni00B5',
    'middot': 'periodcentered',
  };

  static int _named(FontProgram program, String name) {
    if (name.isEmpty) return 0;
    final glyph = program.glyphNamed(name);
    if (glyph != 0) return glyph;
    return switch (_sameNames[name]) {
      null => 0,
      final other => program.glyphNamed(other),
    };
  }

  /// Names that can only be the number of a glyph.
  static final RegExp _decimalName = RegExp(r'^g([1-9]\d{2,4})$');

  /// Some programs name glyphs by their number.
  static final RegExp _numberedName = RegExp(r'^(?:g|glyph|gid)(\d{1,5})$');

  int _trueTypeGlyph(TrueTypeFont font, int code, bool isSymbolic) {
    final name = _names[code];
    if (_decimalName.firstMatch(name)?.group(1) case final digits?) {
      final number = int.parse(digits);
      if (number < font.glyphCount) return number;
    }
    if (name.isNotEmpty) {
      final unicode = unicodeOfGlyph(name)?.runes.first;
      if (font.unicodeCmap case final table? when unicode != null) {
        final glyph = font.lookup(table, unicode);
        if (glyph != 0) return glyph;
      }
      if (font.cmap(1, 0) case final table?) {
        final macCode = macRomanEncoding.indexOf(name);
        if (macCode >= 0) {
          final glyph = font.lookup(table, macCode);
          if (glyph != 0) return glyph;
        }
      }
      final glyph = font.glyphNamed(name);
      if (glyph != 0) return glyph;
    }
    if (font.cmap(3, 0) case final table?) {
      for (final page in const [0xF000, 0, 0xF100, 0xF200]) {
        final glyph = font.lookup(table, page + code);
        if (glyph != 0) return glyph;
      }
    }
    if (font.cmap(1, 0) case final table?) {
      final glyph = font.lookup(table, code);
      if (glyph != 0) return glyph;
    }
    if (name.isEmpty || isSymbolic) {
      if (font.unicodeCmap case final table?) return font.lookup(table, code);
      if (font.cmaps.isEmpty && code < font.glyphCount) return code;
    }
    if (_numberedName.firstMatch(name)?.group(1) case final digits?) {
      final number = int.parse(digits);
      if (number < font.glyphCount) return number;
    }
    return 0;
  }

  void _readType3() {
    isType3 = true;
    final values = dict.numbers('FontMatrix');
    if (values != null && values.length >= 6) matrix = values;
    if (dict['Encoding'] case final PdfDict encoding) {
      var code = 0;
      for (final item in encoding.array('Differences') ?? const <Object?>[]) {
        if (item is num) code = item.toInt();
        if (item is PdfName && code >= 0 && code < 256) {
          _names[code++] = item.value;
        }
      }
    }
    final widths = dict.array('Widths') ?? const <Object?>[];
    final first = dict.integer('FirstChar') ?? 0;
    for (var i = 0; i < widths.length; i++) {
      final code = first + i;
      final width = widths[i];
      if (width is! num || code < 0 || code > 255) continue;
      _widths[code] = width * matrix[0] * 1000;
    }
    for (var code = 0; code < 256; code++) {
      _glyphs[code] = code;
    }
  }

  /// The drawing of a Type 3 glyph.
  PdfStream? charProc(int code) =>
      dict.dict('CharProcs')?.stream(_names[code & 255]);

  void _readComposite(FontSubstitute substitute) {
    final codes = CMap.of(dict['Encoding'], _predefined);
    _codes = codes;
    isVertical = codes.isVertical;
    final descendant = switch (dict.array('DescendantFonts')) {
      [final PdfDict first, ...] => first,
      _ => PdfDict({}, dict.resolver),
    };
    final descriptor = descendant.dict('FontDescriptor');
    program = _embedded(descriptor);
    final ordering =
        descendant.dict('CIDSystemInfo')?.string('Ordering')?.text ?? '';
    collection = CharacterCollection.ofOrdering(ordering);
    if (collection == null) {
      if (dict['Encoding'] case PdfName(:final value)) {
        collection = CharacterCollection.ofMap(value);
      }
    }
    switch (program) {
      case CffFont(:final isCid):
        _isCidKeyed = isCid;
      case TrueTypeFont(cff: CffFont(:final isCid)):
        _isCidKeyed = isCid;
      case null:
        final isCjk =
            collection != null || ordering == 'Japan2' || ordering == 'KR';
        final standard = standardFontFor(
          name,
          descriptor?.integer('Flags') ?? 0,
        );
        replaced = standard;
        if (!isCjk) program = substitute(standard);
        _isNumbered = !isCjk && !codes.isUnicode;
    }
    if (descendant['CIDToGIDMap'] case final PdfStream map) {
      _cidToGlyph = decodeStream(map).bytes;
    }
    _defaultWidth = descendant.number('DW') ?? 1000;
    if (codes.isVertical) _readVerticals(descendant);
    final widths = descendant.array('W') ?? const <Object?>[];
    for (var i = 0; i + 1 < widths.length;) {
      final first = widths[i];
      final second = widths[i + 1];
      if (first is! num) break;
      final start = first.toInt();
      if (second is List<Object?>) {
        for (final (n, item) in second.indexed) {
          final width = dict.resolver.resolve(item);
          if (width is num) _cidWidths[start + n] = width.toDouble();
        }
        i += 2;
        continue;
      }
      if (i + 2 >= widths.length) break;
      final width = widths[i + 2];
      if (second is num && width is num) {
        for (var cid = start; cid <= second && cid - start < 65536; cid++) {
          _cidWidths[cid] = width.toDouble();
        }
      }
      i += 3;
    }
  }

  void _readVerticals(PdfDict descendant) {
    final usual = descendant.numbers('DW2');
    if (usual != null && usual.length >= 2) {
      _originY = usual[0];
      _moveDown = usual[1];
    }
    final list = descendant.array('W2') ?? const <Object?>[];
    for (var i = 0; i + 1 < list.length;) {
      final first = list[i];
      final second = list[i + 1];
      if (first is! num) break;
      final start = first.toInt();
      if (second is List<Object?>) {
        final numbers = PdfDict.asNumbers(second) ?? const [];
        for (var n = 0; n + 2 < numbers.length; n += 3) {
          _verticals[start + n ~/ 3] = (
            numbers[n],
            numbers[n + 1],
            numbers[n + 2],
          );
        }
        i += 2;
        continue;
      }
      if (i + 4 >= list.length) break;
      final numbers = PdfDict.asNumbers(list.sublist(i + 2, i + 5));
      if (second is num && numbers != null && numbers.length == 3) {
        final metrics = (numbers[0], numbers[1], numbers[2]);
        for (var cid = start; cid <= second && cid - start < 65536; cid++) {
          _verticals[cid] = metrics;
        }
      }
      i += 5;
    }
  }

  /// Splits [bytes] into glyphs.
  void show(Uint8List bytes, ShownGlyphs out) {
    out.reserve(bytes.length);
    final codes = _codes;
    if (codes == null) {
      out.length = bytes.length;
      for (var i = 0; i < bytes.length; i++) {
        final code = bytes[i];
        out.codes[i] = code;
        out.glyphs[i] = _glyphs[code];
        out.widths[i] = _widths[code];
        out.spaces[i] = switch (code) {
          32 => 1,
          _ => 0,
        };
      }
      return;
    }
    final isVertical = codes.isVertical;
    if (isVertical && out.verticals.length < bytes.length * 3) {
      out.verticals = Float64List(bytes.length * 3);
    }
    var count = 0;
    for (var at = 0; at < bytes.length;) {
      final size = codes.codeLength(bytes, at);
      var code = 0;
      for (var n = 0; n < size && at + n < bytes.length; n++) {
        code = code * 256 + bytes[at + n];
      }
      at += size;
      final cid = codes.cid(code);
      out.codes[count] = code;
      out.glyphs[count] = _glyphOfCid(cid, code);
      out.widths[count] = switch (size == 1 && _usesByteWidths) {
        true => _widths[code],
        false => _cidWidths[cid] ?? _defaultWidth,
      };
      if (isVertical) {
        final metrics = _verticals[cid];
        final (down, right, up) =
            metrics ?? (_moveDown, out.widths[count] / 2, _originY);
        out.verticals[count * 3] = down;
        out.verticals[count * 3 + 1] = right;
        out.verticals[count * 3 + 2] = up;
      }
      out.spaces[count] = switch (size == 1 && code == 32) {
        true => 1,
        false => 0,
      };
      count++;
    }
    out.length = count;
  }

  int _glyphOfCid(int cid, int code) {
    final map = _cidToGlyph;
    if (map != null && replaced == null) {
      if (cid * 2 + 1 >= map.length) return 0;
      return (map[cid * 2] << 8) | map[cid * 2 + 1];
    }
    if (replaced != null) {
      final text = this.text(code);
      final found = program;
      if (text == null || text.isEmpty || found == null) return 0;
      final name = _nameOfText(text);
      return found.glyphNamed(name);
    }
    if (!_isCidKeyed) return cid;
    return switch (program) {
      final CffFont font => font.glyphOfCid(cid),
      TrueTypeFont(:final cff?) => cff.glyphOfCid(cid),
      _ => cid,
    };
  }

  static final Map<String, String> _textNames = {
    for (final name in [...winAnsiEncoding, ...standardEncoding])
      if (name.isNotEmpty) unicodeOfGlyph(name) ?? '': name,
    '\u00A0': 'space',
    '\u00AD': 'hyphen',
  };

  static String _nameOfText(String text) => _textNames[text] ?? '';

  /// The text that [code] stands for, or null if the file does not say.
  String? text(int code) {
    final mapped = _toUnicode?.text(code);
    if (mapped != null) return mapped;
    final codes = _codes;
    if (codes != null) {
      if (codes.isUnicode) return codes.text(code);
      if (collection case final known?) {
        return _maps(known)?.text(known, codes.cid(code));
      }
      if (!_isNumbered) return null;
      return _numbered[codes.cid(code)];
    }
    if (code < 0 || code > 255) return null;
    final name = _names[code];
    if (name.isNotEmpty) return unicodeOfGlyph(name);
    if (code >= 32 && code < 127) return String.fromCharCode(code);
    return null;
  }
}
