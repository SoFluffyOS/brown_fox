import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/dash.dart';
import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/content/graphics_state.dart';
import 'package:fluffy_pdf/src/content/shading.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/pdf_font.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/graphics/transfer.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// The blend modes in the order that [DisplayList] numbers them.
const List<String> blendModeNames = [
  'Normal', 'Multiply', 'Screen', 'Overlay', 'Darken', 'Lighten', //
  'ColorDodge', 'ColorBurn', 'HardLight', 'SoftLight', 'Difference',
  'Exclusion', 'Hue', 'Saturation', 'Color', 'Luminosity',
];

/// Hands out fonts and outlines. They outlive a page, so the next page that
/// uses the same font finds it ready.
abstract interface class FontProvider {
  PdfFont? font(Object? reference);

  PathBuffer outline(PdfFont font, int glyph);
}

/// Hears about each piece of text, in reading order of the content.
///
/// The corner `x, y` is where the glyph starts on its baseline. The glyph
/// advances by `dx, dy`, and `ux, uy` is one em up from the baseline.
typedef TextSink =
    void Function(
      String text,
      double x,
      double y,
      double dx,
      double dy,
      double ux,
      double uy,
    );

/// Runs content streams.
final class ContentInterpreter {
  ContentInterpreter({
    required this.fonts,
    required this.resolver,
    this.isHidden,
    this.onText,
    DisplayListBuilder? out,
  }) : out = out ?? DisplayListBuilder();

  final FontProvider fonts;
  final PdfResolver resolver;

  /// Whether an optional content group is switched off.
  final bool Function(Object? group)? isHidden;
  final TextSink? onText;
  final DisplayListBuilder out;

  GraphicsState state = GraphicsState();
  final List<GraphicsState> _saved = [];

  /// How many states the content left open that was run last.
  int openStates = 0;
  int _depth = 0;

  /// How many states belong to what called the content that runs.
  int _floor = 0;
  int _operators = 0;

  /// Enough for any real page; stops files made to run forever.
  static const int _maxOperators = 20000000;
  static const int _maxDepth = 24;

  // Operands. Numbers sit in one array; the rest is what came last.
  final Float64List _n = Float64List(64);
  int _count = 0;
  String _name = '';
  Uint8List _string = Uint8List(0);
  bool _hasName = false;

  // The last array, as strings and the numbers between them.
  final List<Uint8List?> _arrayStrings = [];
  Float64List _arrayNumbers = Float64List(64);
  int _arrayLength = 0;

  final PathBuffer _path = PathBuffer();
  double _userX = 0;
  double _userY = 0;
  double _startX = 0;
  double _startY = 0;
  int _pendingClip = 0;

  // The text matrix and the line matrix.
  double _ta = 1, _tb = 0, _tc = 0, _td = 1, _te = 0, _tf = 0;
  double _la = 1, _lb = 0, _lc = 0, _ld = 1, _le = 0, _lf = 0;
  PathBuffer? _textClip;
  final ShownGlyphs _shown = ShownGlyphs();

  int _hiddenDepth = 0;
  int _markedDepth = 0;

  /// Whether color operators are ignored, inside an uncolored pattern.
  bool _isUncolored = false;

  /// Runs [stream] with [resources].
  void run(Uint8List bytes, PdfDict resources) {
    if (_depth > _maxDepth) return;
    _depth++;
    final lexer = Lexer(bytes);
    final parser = ObjectParser(lexer, resolver);
    final base = _saved.length;
    final floor = _floor;
    _floor = base;
    _count = 0;
    // What other content began is not for this one.
    _pendingClip = 0;
    while (true) {
      final token = lexer.next();
      switch (token) {
        case Token.integer || Token.real:
          if (_count < 64) _n[_count++] = lexer.numberValue;
        case Token.keyword:
          if (++_operators > _maxOperators) {
            _floor = floor;
            _depth--;
            return;
          }
          _operator(lexer, parser, resources);
          _count = 0;
          _hasName = false;
        case Token.name:
          _name = lexer.nameValue;
          _hasName = true;
        case Token.string:
          _string = lexer.stringValue;
        case Token.arrayOpen:
          _readArray(lexer, parser);
        case Token.dictOpen:
          parser.readFrom(token);
        case Token.arrayClose || Token.dictClose:
          break;
        case Token.end:
          // A stream may leave states open; what called it must not notice.
          openStates = _saved.length - base;
          while (_saved.length > base) {
            _restore();
          }
          _floor = floor;
          _depth--;
          _pendingClip = 0;
          return;
      }
    }
  }

  void _readArray(Lexer lexer, ObjectParser parser) {
    _arrayLength = 0;
    _arrayStrings.clear();
    while (true) {
      final token = lexer.next();
      if (token == Token.arrayClose || token == Token.end) return;
      if (_arrayLength == _arrayNumbers.length) {
        _arrayNumbers = Float64List(_arrayLength * 2)
          ..setRange(0, _arrayLength, _arrayNumbers);
      }
      switch (token) {
        case Token.integer || Token.real:
          _arrayNumbers[_arrayLength++] = lexer.numberValue;
          _arrayStrings.add(null);
        case Token.string:
          _arrayNumbers[_arrayLength++] = 0;
          _arrayStrings.add(lexer.stringValue);
        case Token.arrayOpen || Token.dictOpen:
          parser.readFrom(token);
        default:
          break;
      }
    }
  }

  void _operator(Lexer lexer, ObjectParser parser, PdfDict resources) {
    final n = _n;
    switch (lexer.keywordCode) {
      // Paths.
      case 0x6D: // m
        if (_count < 2) return;
        _moveTo(n[0], n[1]);
      case 0x6C: // l
        if (_count < 2) return;
        _lineTo(n[0], n[1]);
      case 0x63: // c
        if (_count < 6) return;
        _curveTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 0x76: // v
        if (_count < 4) return;
        _curveTo(_userX, _userY, n[0], n[1], n[2], n[3]);
      case 0x79: // y
        if (_count < 4) return;
        _curveTo(n[0], n[1], n[2], n[3], n[2], n[3]);
      case 0x68: // h
        _close();
      case 0x6572: // re
        if (_count < 4) return;
        _rect(n[0], n[1], n[2], n[3]);
      case 0x53: // S
        _paint(isStroked: true);
      case 0x73: // s
        _close();
        _paint(isStroked: true);
      case 0x66 || 0x46: // f F
        _paint(fill: 1);
      case 0x2A66: // f*
        _paint(fill: 2);
      case 0x42: // B
        _paint(fill: 1, isStroked: true);
      case 0x2A42: // B*
        _paint(fill: 2, isStroked: true);
      case 0x62: // b
        _close();
        _paint(fill: 1, isStroked: true);
      case 0x2A62: // b*
        _close();
        _paint(fill: 2, isStroked: true);
      case 0x6E: // n
        _paint();
      case 0x57: // W
        _pendingClip = 1;
      case 0x2A57: // W*
        _pendingClip = 2;

      // State.
      case 0x71: // q
        _save();
      case 0x51: // Q
        // What called this content still needs its own states.
        if (_saved.length > _floor) _restore();
      case 0x6D63: // cm
        if (_count < 6) return;
        state.concat(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 0x77: // w
        if (_count > 0) state.lineWidth = n[0].abs();
      case 0x4A: // J
        if (_count > 0) state.lineCap = n[0].toInt().clamp(0, 2);
      case 0x6A: // j
        if (_count > 0) state.lineJoin = n[0].toInt().clamp(0, 2);
      case 0x4D: // M
        if (_count > 0) state.miterLimit = math.max(1, n[0]);
      case 0x64: // d
        state.dash = _arrayNumbers.sublist(0, _arrayLength);
        state.dashPhase = 0;
        if (_count > 0) state.dashPhase = n[0];
      case 0x7367: // gs
        _extendedState(resources.dict('ExtGState')?.dict(_name), resources);

      // Colors.
      case 0x67: // g
        _setFill(PdfColorSpace.gray);
      case 0x47: // G
        _setStroke(PdfColorSpace.gray);
      case 0x6772: // rg
        _setFill(PdfColorSpace.rgb);
      case 0x4752: // RG
        _setStroke(PdfColorSpace.rgb);
      case 0x6B: // k
        _setFill(PdfColorSpace.cmyk);
      case 0x4B: // K
        _setStroke(PdfColorSpace.cmyk);
      case 0x7363: // cs
        if (_isUncolored) return;
        final space = _space(resources);
        state
          ..fillSpace = space
          ..fillPattern = null
          ..fillColor = space.rgbOf(space.initial);
      case 0x5343: // CS
        if (_isUncolored) return;
        final space = _space(resources);
        state
          ..strokeSpace = space
          ..strokePattern = null
          ..strokeColor = space.rgbOf(space.initial);
      case 0x6373 || 0x6E6373: // sc scn
        _fillComponents(resources);
      case 0x4353 || 0x4E4353: // SC SCN
        _strokeComponents(resources);
      case 0x6873: // sh
        _shade(resources);

      // Text.
      case 0x5442: // BT
        _ta = _td = _la = _ld = 1;
        _tb = _tc = _te = _tf = _lb = _lc = _le = _lf = 0;
      case 0x5445: // ET
        final clip = _textClip;
        _textClip = null;
        if (clip != null) _clip(clip);
      case 0x6654: // Tf
        if (_count > 0) state.fontSize = n[0];
        state.font = fonts.font(resources.dict('Font')?.raw(_name));
      case 0x6454: // Td
        if (_count < 2) return;
        _nextLine(n[0], n[1]);
      case 0x4454: // TD
        if (_count < 2) return;
        state.leading = -n[1];
        _nextLine(n[0], n[1]);
      case 0x6D54: // Tm
        if (_count < 6) return;
        _ta = _la = n[0];
        _tb = _lb = n[1];
        _tc = _lc = n[2];
        _td = _ld = n[3];
        _te = _le = n[4];
        _tf = _lf = n[5];
      case 0x2A54: // T*
        _nextLine(0, -state.leading);
      case 0x6A54: // Tj
        _show(_string, resources);
      case 0x4A54: // TJ
        _showArray(resources);
      case 0x27: // '
        _nextLine(0, -state.leading);
        _show(_string, resources);
      case 0x22: // "
        if (_count >= 2) {
          state.wordSpace = n[0];
          state.charSpace = n[1];
        }
        _nextLine(0, -state.leading);
        _show(_string, resources);
      case 0x6354: // Tc
        if (_count > 0) state.charSpace = n[0];
      case 0x7754: // Tw
        if (_count > 0) state.wordSpace = n[0];
      case 0x7A54: // Tz
        if (_count > 0) state.horizontalScale = n[0] / 100;
      case 0x4C54: // TL
        if (_count > 0) state.leading = n[0];
      case 0x7354: // Ts
        if (_count > 0) state.rise = n[0];
      case 0x7254: // Tr
        if (_count > 0) state.textMode = n[0].toInt().clamp(0, 7);

      // Objects.
      case 0x6F44: // Do
        _xobject(resources);
      case 0x4942: // BI
        _inlineImage(lexer, parser, resources);
      case 0x434442: // BDC
        _markedDepth++;
        if (_hiddenDepth == 0 && _isHiddenContent(resources)) {
          _hiddenDepth = _markedDepth;
        }
      case 0x434D42: // BMC
        _markedDepth++;
      case 0x434D45: // EMC
        if (_hiddenDepth == _markedDepth) _hiddenDepth = 0;
        if (_markedDepth > 0) _markedDepth--;
      case 0x3164: // d1
        _isUncolored = true;
    }
  }

  bool get _isDrawing => _hiddenDepth == 0 && !state.isClippedAway;

  /// Clips to [path]. If that leaves nothing, what follows is not even
  /// recorded: Impeller loses things that are drawn after such a clip.
  void _clip(PathBuffer path, {bool isEvenOdd = false}) {
    if (path.isFlat) {
      state.isClippedAway = true;
      return;
    }
    out.clip(path, isEvenOdd: isEvenOdd);
  }

  bool _isHiddenContent(PdfDict resources) {
    final test = isHidden;
    if (test == null || !_hasName) return false;
    final group = resources.dict('Properties')?.raw(_name);
    if (group == null) return false;
    return test(group);
  }

  // Paths. Points are moved to the page as they are read.

  void _moveTo(double x, double y) {
    final s = state;
    _path.moveTo(s.a * x + s.c * y + s.e, s.b * x + s.d * y + s.f);
    _userX = _startX = x;
    _userY = _startY = y;
  }

  void _lineTo(double x, double y) {
    if (_path.isEmpty) return _moveTo(x, y);
    final s = state;
    _path.lineTo(s.a * x + s.c * y + s.e, s.b * x + s.d * y + s.f);
    _userX = x;
    _userY = y;
  }

  void _curveTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
  ) {
    if (_path.isEmpty) _moveTo(x1, y1);
    final s = state;
    _path.cubicTo(
      s.a * x1 + s.c * y1 + s.e,
      s.b * x1 + s.d * y1 + s.f,
      s.a * x2 + s.c * y2 + s.e,
      s.b * x2 + s.d * y2 + s.f,
      s.a * x + s.c * y + s.e,
      s.b * x + s.d * y + s.f,
    );
    _userX = x;
    _userY = y;
  }

  void _close() {
    if (_path.isEmpty) return;
    _path.close();
    _userX = _startX;
    _userY = _startY;
  }

  void _rect(double x, double y, double width, double height) {
    _moveTo(x, y);
    _lineTo(x + width, y);
    _lineTo(x + width, y + height);
    _lineTo(x, y + height);
    _close();
  }

  static int _withAlpha(int rgb, double alpha) =>
      ((alpha.clamp(0, 1) * 255 + 0.5).toInt() << 24) | rgb;

  /// The color that [rgb] is drawn in.
  int _ink(int rgb, double alpha) {
    final color = _withAlpha(rgb, alpha);
    return state.transfer?.apply(color) ?? color;
  }

  ShadingData? _readShading(Object? value, PdfDict resources) {
    final data = readShading(value, resources);
    final transfer = state.transfer;
    if (data == null || transfer == null) return data;
    return transfer.applyToShading(data);
  }

  void _paint({int fill = 0, bool isStroked = false}) {
    final path = _path;
    if (!path.isEmpty && _isDrawing && onText == null) {
      if (fill != 0) _fillPath(path, isEvenOdd: fill == 2);
      if (isStroked) _strokePath(path);
    }
    if (_pendingClip != 0) {
      if (!path.isEmpty) _clip(path, isEvenOdd: _pendingClip == 2);
      _pendingClip = 0;
    }
    path.clear();
  }

  /// Whether [content] saves and restores states at most.
  static bool _isBlank(Uint8List content) {
    if (content.length > 64) return false;
    return content.every(
      (byte) => isPdfSpace(byte) || byte == 0x71 || byte == 0x51,
    );
  }

  /// Draws through the soft mask, if there is one.
  void _masked(void Function() draw) {
    final mask = state.mask;
    final group = mask?.dict.stream('G');
    if (mask == null || group == null || _depth >= _maxDepth) return draw();
    // Some programs leave a mask without any content that hides nothing.
    final isLuminosity = mask.dict.name('S') == 'Luminosity';
    if (isLuminosity && _isBlank(decodeStream(group).bytes)) return draw();
    // What is masked is blended as a whole.
    final blend = state.blend;
    out.layer(blend: blend);
    state.blend = 0;
    draw();
    state.blend = blend;
    var backdrop = 0xFF000000;
    if (isLuminosity) {
      final space = PdfColorSpace.parse(
        group.dict.dict('Group')?['CS'],
        group.dict.dict('Resources'),
      );
      final values = mask.dict.numbers('BC');
      if (space != null && values != null) {
        if (values.length >= space.components) {
          backdrop = 0xFF000000 | space.rgbOf(values);
        }
      }
    }
    out.maskLayer(
      isLuminosity: isLuminosity,
      backdrop: backdrop,
      transfer: Transfer.line(mask.dict['TR']),
    );
    final keep = state;
    state = GraphicsState()
      ..a = mask.matrix[0]
      ..b = mask.matrix[1]
      ..c = mask.matrix[2]
      ..d = mask.matrix[3]
      ..e = mask.matrix[4]
      ..f = mask.matrix[5];
    _form(group);
    state = keep;
    out
      ..restore()
      ..restore();
  }

  void _fillPath(PathBuffer path, {bool isEvenOdd = false}) {
    if (state.fillPattern case final pattern?) {
      return _masked(
        () => _patterned(
          pattern,
          state.fillSpace,
          state.fillColor,
          state.fillAlpha,
          () {
            _clip(path, isEvenOdd: isEvenOdd);
          },
        ),
      );
    }
    final color = _ink(state.fillColor, state.fillAlpha);
    if (state.mask == null) {
      return out.fill(path, color, isEvenOdd: isEvenOdd, blend: state.blend);
    }
    _masked(
      () => out.fill(path, color, isEvenOdd: isEvenOdd, blend: state.blend),
    );
  }

  /// Shows [pattern] where [draw] draws.
  void _through(
    Object pattern,
    PdfColorSpace space,
    int color,
    double alpha,
    void Function() draw,
  ) {
    _masked(() {
      final keep = state;
      out.layer(blend: keep.blend);
      state = keep.copy()..blend = 0;
      _patterned(pattern, space, color, alpha, () {});
      out.maskLayer(isLuminosity: false);
      state = keep.copy()
        ..blend = 0
        ..mask = null
        ..transfer = null
        ..fillPattern = null
        ..strokePattern = null
        ..fillColor = 0
        ..strokeColor = 0
        ..fillAlpha = 1
        ..strokeAlpha = 1;
      draw();
      state = keep;
      out
        ..restore()
        ..restore();
    });
  }

  void _strokePath(PathBuffer source) {
    final s = state;
    if (s.strokePattern case final pattern?) {
      return _through(
        pattern,
        s.strokeSpace,
        s.strokeColor,
        s.strokeAlpha,
        () => _strokePath(source),
      );
    }
    final color = _ink(s.strokeColor, s.strokeAlpha);
    final determinant = s.a * s.d - s.b * s.c;
    final scale = math.sqrt(determinant.abs());
    if (scale < 1e-9) return;
    var path = source;
    if (s.dash.isNotEmpty) {
      path = dashed(
        path,
        [for (final length in s.dash) length * scale],
        s.dashPhase * scale,
      );
    }
    final isEven =
        (s.a * s.a + s.b * s.b - s.c * s.c - s.d * s.d).abs() <
        0.02 * determinant.abs();
    if (isEven || s.lineWidth == 0) {
      void draw() => out.stroke(
        path,
        color,
        width: s.lineWidth * scale,
        miter: s.miterLimit,
        cap: s.lineCap,
        join: s.lineJoin,
        blend: s.blend,
      );
      if (s.mask == null) return draw();
      return _masked(draw);
    }
    // The pen is an ellipse on the page: draw in user space instead.
    final inverse = 1 / determinant;
    final user = PathBuffer()
      ..addPath(
        path,
        s.d * inverse,
        -s.b * inverse,
        -s.c * inverse,
        s.a * inverse,
        (s.c * s.f - s.d * s.e) * inverse,
        (s.b * s.e - s.a * s.f) * inverse,
      );
    _masked(() {
      out
        ..save()
        ..transform(s.matrix)
        ..stroke(
          user,
          color,
          width: s.lineWidth,
          miter: s.miterLimit,
          cap: s.lineCap,
          join: s.lineJoin,
          blend: s.blend,
        )
        ..restore();
    });
  }

  // State.

  void _save() {
    if (_saved.length > 4096) return;
    _saved.add(state.copy());
    out.save();
  }

  void _restore() {
    if (_saved.isEmpty) return;
    state = _saved.removeLast();
    out.restore();
  }

  void _extendedState(PdfDict? dict, PdfDict resources) {
    if (dict == null) return;
    final s = state;
    for (final key in dict.entries.keys) {
      switch (key) {
        case 'LW':
          s.lineWidth = dict.number(key) ?? s.lineWidth;
        case 'LC':
          s.lineCap = (dict.integer(key) ?? 0).clamp(0, 2);
        case 'LJ':
          s.lineJoin = (dict.integer(key) ?? 0).clamp(0, 2);
        case 'ML':
          s.miterLimit = dict.number(key) ?? s.miterLimit;
        case 'D':
          final values = dict.array(key);
          if (values == null || values.length < 2) break;
          final lengths = values[0];
          if (lengths is List<Object?>) {
            s.dash = PdfDict.asNumbers(lengths) ?? const [];
          }
          if (values[1] case final num phase) s.dashPhase = phase.toDouble();
        case 'Font':
          final values = dict['Font'];
          if (values is! List<Object?> || values.length < 2) break;
          s.font = fonts.font(values[0]);
          if (values[1] case final num size) s.fontSize = size.toDouble();
        case 'ca':
          s.fillAlpha = dict.number(key) ?? 1;
        case 'CA':
          s.strokeAlpha = dict.number(key) ?? 1;
        case 'BM':
          s.blend = _blendMode(dict[key]);
        case 'SMask':
          s.mask = switch (dict[key]) {
            final PdfDict mask => SoftMask(mask, s.matrix),
            _ => null,
          };
        // The second one counts if there are both.
        case 'TR' when !dict.has('TR2'):
        case 'TR2':
          s.transfer = _transfer(dict[key]);
      }
    }
  }

  /// Kept, so that a picture drawn twice with the same one is one picture.
  final Map<Object, Transfer?> _transfers = Map.identity();

  Transfer? _transfer(Object? value) {
    if (value == null) return null;
    return _transfers[value] ??= Transfer.parse(value, resolver);
  }

  int _blendMode(Object? value) {
    final names = switch (value) {
      PdfName(value: final name) => [name],
      final List<Object?> list => [
        for (final item in list)
          if (resolver.resolve(item) case PdfName(value: final name)) name,
      ],
      _ => const <String>[],
    };
    for (final name in names) {
      final index = blendModeNames.indexOf(name);
      if (index >= 0) return index;
    }
    return 0;
  }

  // Colors.

  void _setFill(PdfColorSpace space) {
    if (_isUncolored || _count < space.components) return;
    state
      ..fillSpace = space
      ..fillPattern = null
      ..fillColor = space.rgbOf(_n);
  }

  void _setStroke(PdfColorSpace space) {
    if (_isUncolored || _count < space.components) return;
    state
      ..strokeSpace = space
      ..strokePattern = null
      ..strokeColor = space.rgbOf(_n);
  }

  final Map<(PdfDict, String), PdfColorSpace> _spaces = {};

  PdfColorSpace _space(PdfDict resources) => _spaces[(resources, _name)] ??=
      PdfColorSpace.parse(PdfName(_name), resources) ?? PdfColorSpace.gray;

  Object? _pattern(PdfDict resources) {
    if (!_hasName) return null;
    return resources.dict('Pattern')?[_name];
  }

  int _componentColor(PdfColorSpace space, int before) {
    final base = switch (space) {
      PatternSpace(:final base) => base,
      final other => other,
    };
    if (base == null || _count < base.components) return before;
    return base.rgbOf(_n.sublist(0, _count));
  }

  void _fillComponents(PdfDict resources) {
    if (_isUncolored) return;
    state
      ..fillPattern = _pattern(resources)
      ..fillColor = _componentColor(state.fillSpace, state.fillColor);
  }

  void _strokeComponents(PdfDict resources) {
    if (_isUncolored) return;
    state
      ..strokePattern = _pattern(resources)
      ..strokeColor = _componentColor(state.strokeSpace, state.strokeColor);
  }

  List<double> _patternMatrix(PdfDict dict) {
    final own = dict.numbers('Matrix');
    final base = _patternBase;
    if (own == null || own.length < 6) return base.matrix;
    final result = base.copy()
      ..concat(own[0], own[1], own[2], own[3], own[4], own[5]);
    return result.matrix;
  }

  /// The state at the start of the page or form: patterns ignore later `cm`.
  GraphicsState _patternBase = GraphicsState();

  /// How large the pixels of an image have to be, in points, to keep their
  /// edges.
  double coarseFrom = 2;

  /// Sets the matrix that the content starts with.
  void setBaseMatrix(List<double> matrix) {
    state
      ..a = matrix[0]
      ..b = matrix[1]
      ..c = matrix[2]
      ..d = matrix[3]
      ..e = matrix[4]
      ..f = matrix[5];
    _patternBase = state.copy();
  }

  void _patterned(
    Object pattern,
    PdfColorSpace space,
    int color,
    double alpha,
    void Function() clip,
  ) {
    // The clip only lasts for this.
    final wasClippedAway = state.isClippedAway;
    void end() {
      out.restore();
      state.isClippedAway = wasClippedAway;
    }

    final alphaByte = (alpha.clamp(0, 1) * 255 + 0.5).toInt();
    if (pattern is PdfDict) {
      final shading = _readShading(pattern['Shading'], pattern);
      if (shading == null) return;
      out.save();
      clip();
      if (!state.isClippedAway) {
        out.shading(
          shading,
          _patternMatrix(pattern),
          alpha: alphaByte,
          blend: state.blend,
        );
      }
      return end();
    }
    if (pattern is! PdfStream || _depth >= _maxDepth) return;
    final dict = pattern.dict;
    final box = dict.numbers('BBox');
    if (box == null || box.length < 4) return;
    final stepX = (dict.number('XStep') ?? 0).abs();
    final stepY = (dict.number('YStep') ?? 0).abs();
    final matrix = _patternMatrix(dict);
    final scale = math.sqrt(
      (matrix[0] * matrix[3] - matrix[1] * matrix[2]).abs(),
    );
    if (scale < 1e-9) return;
    // The cell is drawn at the size it has on the page, so that its text is
    // sharp, and moved without scaling.
    final cell = ContentInterpreter(
      fonts: fonts,
      resolver: resolver,
      isHidden: isHidden,
    ).._depth = _depth + 1;
    cell
      ..setBaseMatrix([scale, 0, 0, scale, 0, 0])
      ..state.transfer = state.transfer;
    if (dict.integer('PaintType') == 2) {
      cell
        .._isUncolored = true
        ..state.fillColor = color
        ..state.strokeColor = color;
    }
    cell.run(
      decodeStream(pattern).bytes,
      dict.dict('Resources') ?? PdfDict({}, resolver),
    );
    out.save();
    clip();
    if (state.isClippedAway) return end();
    out.pattern(
      (
        cell: cell.out.build(),
        left: math.min(box[0], box[2]) * scale,
        top: math.min(box[1], box[3]) * scale,
        right: math.max(box[0], box[2]) * scale,
        bottom: math.max(box[1], box[3]) * scale,
        stepX:
            switch (stepX) {
              0 => (box[2] - box[0]).abs(),
              _ => stepX,
            } *
            scale,
        stepY:
            switch (stepY) {
              0 => (box[3] - box[1]).abs(),
              _ => stepY,
            } *
            scale,
      ),
      [
        matrix[0] / scale,
        matrix[1] / scale,
        matrix[2] / scale,
        matrix[3] / scale,
        matrix[4],
        matrix[5],
      ],
      alpha: alphaByte,
      blend: state.blend,
    );
    end();
  }

  void _shade(PdfDict resources) {
    if (!_isDrawing || onText != null) return;
    final shading = _readShading(resources.dict('Shading')?[_name], resources);
    if (shading == null) return;
    _masked(
      () => out.shading(
        shading,
        state.matrix,
        alpha: (state.fillAlpha.clamp(0, 1) * 255 + 0.5).toInt(),
        blend: state.blend,
      ),
    );
  }

  // Text.

  List<double> _textMatrices() => [
    _ta, _tb, _tc, _td, _te, _tf, _la, _lb, _lc, _ld, _le, _lf, //
  ];

  void _setTextMatrices(List<double> values) {
    _ta = values[0];
    _tb = values[1];
    _tc = values[2];
    _td = values[3];
    _te = values[4];
    _tf = values[5];
    _la = values[6];
    _lb = values[7];
    _lc = values[8];
    _ld = values[9];
    _le = values[10];
    _lf = values[11];
  }

  void _nextLine(double x, double y) {
    _le += x * _la + y * _lc;
    _lf += x * _lb + y * _ld;
    _ta = _la;
    _tb = _lb;
    _tc = _lc;
    _td = _ld;
    _te = _le;
    _tf = _lf;
  }

  void _advance(double x, double y) {
    _te += x * _ta + y * _tc;
    _tf += x * _tb + y * _td;
  }

  void _showArray(PdfDict resources) {
    final font = state.font;
    for (var i = 0; i < _arrayLength; i++) {
      final string = _arrayStrings[i];
      if (string != null) {
        _show(string, resources);
        continue;
      }
      final shift = -_arrayNumbers[i] / 1000 * state.fontSize;
      if (font != null && font.isVertical) {
        _advance(0, shift);
      } else {
        _advance(shift * state.horizontalScale, 0);
      }
    }
  }

  /// Shows [bytes] in a font of the system through the patterns that fill and
  /// stroke them.
  void _showThroughPatterns(Uint8List bytes, PdfDict resources) {
    final s = state;
    final mode = s.textMode;
    final start = _textMatrices();
    final isFilled = mode % 4 == 0 || mode % 4 == 2;
    final isStroked = mode % 4 == 1 || mode % 4 == 2;
    void show(int only) {
      _setTextMatrices(start);
      final before = state.textMode;
      state.textMode = only;
      _show(bytes, resources);
      state.textMode = before;
    }

    if (isFilled) {
      switch (s.fillPattern) {
        case null:
          show(0);
        case final pattern:
          _through(
            pattern,
            s.fillSpace,
            s.fillColor,
            s.fillAlpha,
            () => show(0),
          );
      }
    }
    if (!isStroked) return;
    switch (s.strokePattern) {
      case null:
        show(1);
      case final pattern:
        _through(
          pattern,
          s.strokeSpace,
          s.strokeColor,
          s.strokeAlpha,
          () => show(1),
        );
    }
  }

  void _show(Uint8List bytes, PdfDict resources) {
    final font = state.font;
    if (font == null || bytes.isEmpty) return;
    final s = state;
    final needsPatterns = switch (s.textMode) {
      0 || 4 => s.fillPattern != null,
      1 || 5 => s.strokePattern != null,
      2 || 6 => s.fillPattern != null || s.strokePattern != null,
      _ => false,
    };
    if (needsPatterns &&
        font.program == null &&
        !font.isType3 &&
        _isDrawing &&
        onText == null) {
      return _showThroughPatterns(bytes, resources);
    }
    final size = s.fontSize;
    final across = size * s.horizontalScale;
    // From the em square to the page.
    final xa = across * _ta;
    final xb = across * _tb;
    final ya = size * _tc;
    final yb = size * _td;
    final a = xa * s.a + xb * s.c;
    final b = xa * s.b + xb * s.d;
    final c = ya * s.a + yb * s.c;
    final d = ya * s.b + yb * s.d;
    final shown = _shown;
    font.show(bytes, shown);
    final length = shown.length;
    final sink = onText;
    final isPainted = _isDrawing && sink == null;
    if (font.isType3) {
      return _showType3(font, resources, length, a, b, c, d, isPainted);
    }
    final mode = s.textMode;
    final isFilled = mode == 0 || mode == 2 || mode == 4 || mode == 6;
    final isStroked = mode == 1 || mode == 2 || mode == 5 || mode == 6;
    final isPlain =
        mode == 0 && s.fillPattern == null && s.mask == null && isPainted;
    final hasOutlines = font.program != null;
    final fontKey = font.id << 16;
    final color = _ink(s.fillColor, s.fillAlpha);
    var matrix = -1;
    // The matrices of the text and the page together move the pen.
    final pa = _ta * s.a + _tb * s.c;
    final pb = _ta * s.b + _tb * s.d;
    final pc = _tc * s.a + _td * s.c;
    final pd = _tc * s.b + _td * s.d;
    var x = _te * s.a + _tf * s.c + s.e + s.rise * pc;
    var y = _te * s.b + _tf * s.d + s.f + s.rise * pd;
    var moved = 0.0;
    final isVertical = font.isVertical;

    for (var i = 0; i < length; i++) {
      final width = shown.widths[i] / 1000;
      final glyph = shown.glyphs[i];
      var advance = switch (isVertical) {
        true => shown.verticals[i * 3] / 1000 * size + s.charSpace,
        false => width * size + s.charSpace,
      };
      if (shown.spaces[i] == 1) advance += s.wordSpace;
      if (!isVertical) advance *= s.horizontalScale;
      var gx = x;
      var gy = y;
      if (isVertical) {
        final right = shown.verticals[i * 3 + 1] / 1000;
        final up = shown.verticals[i * 3 + 2] / 1000;
        gx -= right * a + up * c;
        gy -= right * b + up * d;
      }
      if (sink != null) {
        final text = font.text(shown.codes[i]);
        if (text != null) sink(text, gx, gy, width * a, width * b, c, d);
      } else if (isPlain && hasOutlines) {
        if (glyph != 0 || font.replaced == null) {
          var id = matrix;
          final squeeze = _squeeze(font, glyph, shown.widths[i]);
          final shift = _shift(font, glyph, shown.widths[i]);
          gx += shift * a;
          gy += shift * b;
          if (squeeze != 1) {
            id = out.glyphMatrix(a * squeeze, b * squeeze, c, d);
          } else if (id < 0) {
            id = matrix = out.glyphMatrix(a, b, c, d);
          }
          out.glyph(fontKey | glyph, id, gx, gy, color, s.blend);
        } else {
          _systemText(font, shown.codes[i], a, b, c, d, gx, gy, width);
        }
      } else if (isPainted && !hasOutlines) {
        final code = shown.codes[i];
        if (isFilled) _systemText(font, code, a, b, c, d, gx, gy, width);
        if (isStroked) {
          _systemText(
            font,
            code,
            a,
            b,
            c,
            d,
            gx,
            gy,
            width,
            isStroked: true,
          );
        }
      } else if (isPainted && mode != 3 || mode >= 4) {
        final squeeze = _squeeze(font, glyph, shown.widths[i]);
        final shift = _shift(font, glyph, shown.widths[i]);
        gx += shift * a;
        gy += shift * b;
        final path = PathBuffer()
          ..addPath(
            _outlineOf(font, glyph),
            a * squeeze,
            b * squeeze,
            c,
            d,
            gx,
            gy,
          );
        if (isPainted && isFilled) _fillPath(path);
        if (isPainted && isStroked) _strokePath(path);
        if (mode >= 4 && sink == null) {
          (_textClip ??= PathBuffer()).addPath(path, 1, 0, 0, 1, 0, 0);
        }
      }
      moved += advance;
      if (isVertical) {
        x += advance * pc;
        y += advance * pd;
      } else {
        x += advance * pa;
        y += advance * pb;
      }
    }
    if (isVertical) {
      _advance(0, moved);
    } else {
      _advance(moved, 0);
    }
  }

  PathBuffer _outlineOf(PdfFont font, int glyph) => fonts.outline(font, glyph);

  /// How much narrower a glyph of a replacement font has to be to fit.
  static double _squeeze(PdfFont font, int glyph, double width) {
    if (font.replaced == null || width <= 0) return 1;
    final own = font.program?.advance(glyph) ?? 0;
    if (own <= width * 1.03) return 1;
    return width / own;
  }

  /// How far to move a glyph of a replacement font, in ems, to have it in the
  /// middle of a wider one.
  static double _shift(PdfFont font, int glyph, double width) {
    if (font.replaced == null || font.isComposite) return 0;
    final own = font.program?.advance(glyph) ?? 0;
    if (own <= 0 || width <= own + 1) return 0;
    return (width - own) / 2000;
  }

  void _systemText(
    PdfFont font,
    int code,
    double a,
    double b,
    double c,
    double d,
    double x,
    double y,
    double width, {
    bool isStroked = false,
  }) {
    final text = font.text(code);
    if (text == null || text.trim().isEmpty) return;
    var style = 0;
    if (isStroked) style |= TextStyles.stroked;
    if (font.isVertical) style |= TextStyles.vertical;
    if (font.replaced case final like?) {
      if (like.isBold) style |= TextStyles.bold;
      if (like.isItalic) style |= TextStyles.italic;
      style |= switch (like.family) {
        StandardFamily.serif => TextStyles.serif,
        StandardFamily.mono => TextStyles.mono,
        _ => 0,
      };
    }
    // Shared characters look different in each of these languages.
    final language = switch (font.collection) {
      null => 0,
      final known => (known.index + 1) << TextStyles.languageShift,
    };
    final s = state;
    final em = math.sqrt((a * d - b * c).abs());
    final scale = math.sqrt((s.a * s.d - s.b * s.c).abs());
    out.text(
      text,
      [a, b, c, d, x, y],
      width,
      switch (isStroked) {
        true => _ink(s.strokeColor, s.strokeAlpha),
        false => _ink(s.fillColor, s.fillAlpha),
      },
      style | language,
      line: switch (em) {
        0 => 0,
        _ => s.lineWidth * scale / em,
      },
    );
  }

  void _showType3(
    PdfFont font,
    PdfDict resources,
    int length,
    double a,
    double b,
    double c,
    double d,
    bool isPainted,
  ) {
    // The glyphs run other content, which reuses the operands.
    final codes = Int32List.fromList(
      Int32List.sublistView(_shown.codes, 0, length),
    );
    final widths = Float64List.fromList(
      Float64List.sublistView(_shown.widths, 0, length),
    );
    final glyphResources = font.dict.dict('Resources') ?? resources;
    for (var i = 0; i < length; i++) {
      final s = state;
      final tx = _te + s.rise * _tc;
      final ty = _tf + s.rise * _td;
      final x = tx * s.a + ty * s.c + s.e;
      final y = tx * s.b + ty * s.d + s.f;
      final proc = font.charProc(codes[i]);
      final sink = onText;
      final width = widths[i] / 1000;
      if (sink != null) {
        final text = font.text(codes[i]);
        if (text != null) sink(text, x, y, width * a, width * b, c, d);
      } else if (isPainted && proc != null && s.textMode != 3) {
        _save();
        final wasUncolored = _isUncolored;
        final keep = _textMatrices();
        state
          ..a = a
          ..b = b
          ..c = c
          ..d = d
          ..e = x
          ..f = y
          ..strokeColor = state.fillColor;
        final [ma, mb, mc, md, me, mf, ...] = font.matrix;
        state.concat(ma, mb, mc, md, me, mf);
        run(decodeStream(proc).bytes, glyphResources);
        _isUncolored = wasUncolored;
        _setTextMatrices(keep);
        _restore();
      }
      var advance = width * state.fontSize + state.charSpace;
      if (codes[i] == 32) advance += state.wordSpace;
      _advance(advance * state.horizontalScale, 0);
    }
  }

  // Objects.

  void _xobject(PdfDict resources) {
    final object = resources.dict('XObject')?[_name];
    if (object is! PdfStream) return;
    if (isHidden case final test?) {
      final group = object.dict.raw('OC');
      if (group != null && test(group)) return;
    }
    switch (object.dict.name('Subtype')) {
      case 'Image':
        _image(object, resources);
      case 'Form':
        _drawForm(object, resources);
    }
  }

  void _drawForm(PdfStream form, PdfDict resources) {
    if (!_isDrawing || _depth >= _maxDepth) return;
    final s = state;
    final group = form.dict.dict('Group');
    final isGroup =
        group?.name('S') == 'Transparency' &&
        (s.fillAlpha < 1 ||
            s.blend != 0 ||
            s.mask != null ||
            // What is in any other group blends with what is below it.
            (group?.boolean('I') ?? false) &&
                _usesBlending(form.dict.dict('Resources')));
    if (!isGroup) return _form(form, resources);
    _masked(() {
      _save();
      out.layer(
        blend: s.blend,
        alpha: (s.fillAlpha.clamp(0, 1) * 255 + 0.5).toInt(),
      );
      state
        ..fillAlpha = 1
        ..strokeAlpha = 1
        ..blend = 0
        ..mask = null;
      _form(form, resources);
      out.restore();
      _restore();
    });
  }

  static bool _usesBlending(PdfDict? resources) {
    final states = resources?.dict('ExtGState');
    if (states == null) return false;
    for (final key in states.entries.keys) {
      final mode = states.dict(key)?.name('BM');
      if (mode != null && mode != 'Normal' && mode != 'Compatible') return true;
    }
    return false;
  }

  /// Draws [form] in the state there is, and brings the state back.
  void _form(PdfStream form, [PdfDict? fallback]) {
    final dict = form.dict;
    final savedText = _textMatrices();
    final savedBase = _patternBase;
    _save();
    final matrix = dict.numbers('Matrix');
    if (matrix != null && matrix.length >= 6) {
      final [a, b, c, d, e, f, ...] = matrix;
      state.concat(a, b, c, d, e, f);
    }
    _patternBase = state.copy();
    final box = dict.numbers('BBox');
    if (box != null && box.length >= 4) {
      _path.clear();
      _rect(box[0], box[1], box[2] - box[0], box[3] - box[1]);
      _clip(_path);
      _path.clear();
    }
    run(
      decodeStream(form).bytes,
      dict.dict('Resources') ?? fallback ?? PdfDict({}, resolver),
    );
    _patternBase = savedBase;
    _restore();
    _setTextMatrices(savedText);
  }

  /// Draws the appearance [form] of an annotation inside [rect].
  void annotation(PdfStream form, List<double> rect) {
    final box = form.dict.numbers('BBox');
    if (box == null || box.length < 4) return;
    final [a, b, c, d, e, f] = switch (form.dict.numbers('Matrix')) {
      final values? when values.length >= 6 => values.sublist(0, 6),
      _ => const [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
    };
    var left = double.infinity;
    var bottom = double.infinity;
    var right = double.negativeInfinity;
    var top = double.negativeInfinity;
    for (final (x, y) in [
      (box[0], box[1]),
      (box[2], box[1]),
      (box[0], box[3]),
      (box[2], box[3]),
    ]) {
      final px = a * x + c * y + e;
      final py = b * x + d * y + f;
      left = math.min(left, px);
      right = math.max(right, px);
      bottom = math.min(bottom, py);
      top = math.max(top, py);
    }
    if (right - left <= 0 || top - bottom <= 0) return;
    final rectLeft = math.min(rect[0], rect[2]);
    final rectBottom = math.min(rect[1], rect[3]);
    final scaleX = (rect[2] - rect[0]).abs() / (right - left);
    final scaleY = (rect[3] - rect[1]).abs() / (top - bottom);
    _save();
    state.concat(
      scaleX,
      0,
      0,
      scaleY,
      rectLeft - left * scaleX,
      rectBottom - bottom * scaleY,
    );
    _drawForm(form, PdfDict({}, resolver));
    _restore();
  }

  void _image(PdfStream stream, PdfDict resources) {
    if (!_isDrawing || onText != null) return;
    final dict = stream.dict;
    final width = dict.integer('Width') ?? dict.integer('W') ?? 0;
    final height = dict.integer('Height') ?? dict.integer('H') ?? 0;
    if (width <= 0 || height <= 0) return;
    final s = state;
    final isStencil = dict.boolean('ImageMask') ?? dict.boolean('IM') ?? false;
    final extent = math.max(
      math.sqrt(s.a * s.a + s.b * s.b) / width,
      math.sqrt(s.c * s.c + s.d * s.d) / height,
    );
    // The pixels of a coarse image are meant to be seen.
    final isCoarse =
        extent >= coarseFrom && !(dict.boolean('Interpolate') ?? false);
    final use = ImageUse(
      stream,
      resources,
      width,
      height,
      extent,
      transfer: state.transfer,
    );
    // Images are drawn from the top down in a unit square.
    final matrix = [s.a, s.b, -s.c, -s.d, s.c + s.e, s.d + s.f];
    final pattern = s.fillPattern;
    if (isStencil && pattern != null) {
      return _masked(() {
        out.layer(blend: s.blend);
        _patterned(pattern, s.fillSpace, s.fillColor, s.fillAlpha, () {
          final path = PathBuffer()
            ..moveTo(s.e, s.f)
            ..lineTo(s.a + s.e, s.b + s.f)
            ..lineTo(s.a + s.c + s.e, s.b + s.d + s.f)
            ..lineTo(s.c + s.e, s.d + s.f)
            ..close();
          _clip(path);
        });
        out
          ..maskLayer(isLuminosity: false)
          ..image(use, matrix, 0xFF000000)
          ..restore()
          ..restore();
      });
    }
    final color = switch (isStencil) {
      true => _ink(s.fillColor, s.fillAlpha),
      false => _withAlpha(0xFFFFFF, s.fillAlpha),
    };
    _masked(
      () => out.image(
        use,
        matrix,
        color,
        blend: s.blend,
        isCoarse: isCoarse,
      ),
    );
  }

  static const Map<String, String> _longKeys = {
    'BPC': 'BitsPerComponent',
    'CS': 'ColorSpace',
    'D': 'Decode',
    'DP': 'DecodeParms',
    'F': 'Filter',
    'H': 'Height',
    'IM': 'ImageMask',
    'I': 'Interpolate',
    'W': 'Width',
  };

  void _inlineImage(Lexer lexer, ObjectParser parser, PdfDict resources) {
    final entries = <String, Object?>{};
    while (true) {
      final token = lexer.next();
      if (token == Token.end) return;
      if (token == Token.keyword) break;
      if (token != Token.name) continue;
      final key = lexer.nameValue;
      final value = parser.read();
      final long = _longKeys[key];
      // Where a file has both, the short name counts.
      if (long == null && entries.containsKey(key)) continue;
      entries[long ?? key] = value;
    }
    final start = lexer.position + 1;
    final dict = PdfDict(entries, resolver);
    final bytes = lexer.bytes;
    var end = start;
    if (!entries.containsKey('Filter')) {
      // Without a filter the size is known, and the data may contain `EI`.
      final bits = switch (dict.boolean('ImageMask')) {
        true => 1,
        _ => dict.integer('BitsPerComponent') ?? 8,
      };
      final components =
          PdfColorSpace.parse(dict['ColorSpace'], resources)?.components ?? 1;
      final row = ((dict.integer('Width') ?? 0) * bits * components + 7) >> 3;
      end = start + row * (dict.integer('Height') ?? 0);
    }
    for (; end + 1 < lexer.end; end++) {
      final isEnd =
          bytes[end] == 0x45 &&
          bytes[end + 1] == 0x49 &&
          (end == start || isPdfSpace(bytes[end - 1])) &&
          (end + 2 >= lexer.end || isPdfSpace(bytes[end + 2])) &&
          _looksLikeContent(bytes, end + 2, lexer.end);
      if (isEnd) break;
    }
    // The image is needed for longer than the memory of the content lasts.
    final data = bytes.sublist(
      start.clamp(0, lexer.end),
      end.clamp(start.clamp(0, lexer.end), lexer.end),
    );
    lexer.position = math.min(end + 2, lexer.end);
    _image(PdfStream(dict, () => data), resources);
  }

  /// Whether the bytes after an `EI` are text, not more image data.
  static bool _looksLikeContent(Uint8List bytes, int from, int end) {
    for (var i = from; i < end && i < from + 12; i++) {
      final byte = bytes[i];
      if (byte > 126 || (byte < 32 && !isPdfSpace(byte))) return false;
    }
    return true;
  }
}
