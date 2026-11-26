import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/document/svg_style_memo.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/render/render.dart';

/// A document parsed and styled, before anything about drawing it is
/// known: plain Dart objects, which any isolate can make and hand to the
/// root isolate, where the picture is drawn.
final class SvgParsedDocument {
  SvgParsedDocument._({
    required this.arena,
    required this.root,
    required this.pool,
    required this.engine,
    required this.cascade,
    required this.instances,
    required this.width,
    required this.height,
    required this.sized,
    required this.rasterizes,
    required this.filters,
    required this.mayShowPictures,
    required this.mayHaveText,
    required this.mayBlend,
    required this.customProperties,
    required this.paths,
  });

  final DocumentArena arena;
  final int root;
  final StylePool pool;

  /// The style engine, when the cascade ran; otherwise every element took
  /// its style from [instances] and [cascade] makes the engine when
  /// drawing needs one.
  final StyleEngine? engine;
  final StyleEngine Function() cascade;
  final SvgInstanceStyles? instances;

  /// The natural size.
  final double width;
  final double height;

  /// Whether the root gives a width or a height of its own.
  final bool sized;

  /// Whether a pattern is drawn, rasterized at the resolution drawn at.
  final bool rasterizes;

  /// The `<filter>` elements.
  final List<int> filters;
  final bool mayShowPictures;
  final bool mayHaveText;
  final bool mayBlend;
  final bool customProperties;

  /// The path data of the `<path>` elements read into numbers, by element,
  /// when the document was parsed off the root isolate.
  final Map<int, SvgPathData>? paths;

  /// Parses and styles [source], or returns `null` when it holds no
  /// `<svg>` element. Styles come from [memo] when a document like it was
  /// styled before, and are kept in it when [learn] is set; [currentColor]
  /// (ARGB) is the root's `color`. With [readPaths] the path data of every
  /// `<path>` is read into numbers, which drawing then only replays.
  static SvgParsedDocument? parse(
    String source, {
    required SvgStyleMemo memo,
    int? currentColor,
    bool learn = true,
    bool readPaths = false,
  }) {
    final atoms = memo.atoms;
    final pool = memo.pool;
    // An icon has a handful of nodes; the default lanes hold a thousand,
    // about 100 KB a picture. The lanes grow if more are needed.
    final arena = DocumentArena.xml(
      atoms,
      capacity: (source.length ~/ 32).clamp(16, 1024),
    );
    final document = SvgXmlParser(arena).parse(source);
    // The root's color, when given, is an author rule of its own.
    final rootColor = switch (currentColor) {
      final color? =>
        (((color & 0xFFFFFF) << 8) | (color >>> 24))
            .toRadixString(16)
            .padLeft(8, '0'),
      null => '',
    };
    final sheets = <String>[];
    var root = DocumentArena.noNode;
    final svg = arena.atoms.intern('svg');
    final filter = arena.atoms.intern('filter');
    final pattern = arena.atoms.intern('pattern');
    final pathTag = arena.atoms.intern('path');
    final d = arena.atoms.intern('d');
    final paths = switch (readPaths) {
      true => <int, SvgPathData>{},
      false => null,
    };
    // Pattern tiles and most filters are rasterized at the resolution drawn
    // at.
    var rasterizes = false;
    final filters = <int>[];
    // Whether any element may show a picture or set text, so documents
    // with none, as most icons, are not walked again to find out.
    final imageTag = arena.atoms.intern('image');
    final feImage = arena.atoms.intern('feimage');
    final text = arena.atoms.intern('text');
    final typeName = arena.atoms.intern('type');
    var mayShowPictures = false;
    var mayHaveText = false;
    // `mix-blend-mode` is no presentation attribute: only a sheet or a
    // `style` attribute can set it; nor can a custom property be one.
    var mayBlend = false;
    var customProperties = false;
    for (final node in arena.descendants(document)) {
      final tag = arena.tagAtom[node];
      if (root == DocumentArena.noNode && tag == svg) root = node;
      if (tag == pattern) rasterizes = true;
      if (tag == filter) filters.add(node);
      if (tag == imageTag || tag == feImage) mayShowPictures = true;
      if (tag == text) mayHaveText = true;
      if (paths != null && tag == pathTag) {
        if (svgPathDataOf(arena, node, d) case final data?) paths[node] = data;
      }
      if (tag == Atoms.style && _isCss(arena.attribute(node, typeName))) {
        final sheet = arena.textContent(node);
        mayBlend = mayBlend || sheet.contains('blend');
        sheets.add(sheet);
      }
      if (mayBlend && customProperties) continue;
      if (arena.attribute(node, Atoms.style) case final inline?) {
        mayBlend = mayBlend || inline.contains('blend');
        customProperties = customProperties || inline.contains('--');
      }
    }
    if (root == DocumentArena.noNode) return null;
    customProperties = customProperties || sheets.isNotEmpty;
    // Every element of a picture is drawn, so all are styled in one pass;
    // past the first 800 a page's would be left for when something reads
    // them, one at a time, which costs more each.
    StyleEngine cascade() {
      SvgParsedDocument.cascades++;
      final engine = StyleEngine.svg(arena, pool: pool, sharedAtoms: true)
        ..styleOnDemand = false
        // Pictures without sheets of their own share the styles their
        // elements are given, as most icons are styled alike.
        ..sharesStylesAcrossDocuments = true;
      if (rootColor.isNotEmpty) {
        engine.addAuthorSheet('svg { color: #$rootColor }');
      }
      for (final sheet in sheets) {
        engine.addAuthorSheet(sheet);
      }
      engine.resolveAll();
      return engine;
    }

    // A document whose elements all stand where elements of one styled
    // before under the same sheets stood takes their styles, and those of
    // the copies its `<use>` elements show; the cascade runs only if
    // drawing meets a copy styled no other time.
    final remembers = SvgStyleMemo.remembersUnder(sheets);
    final remembered = switch (remembers) {
      true => memo.fill(arena, rootColor, sheets: sheets),
      false => null,
    };
    StyleEngine? engine;
    var instances = remembered;
    if (remembered == null) {
      engine = cascade();
      if (remembers && learn) {
        instances = memo.learn(arena, rootColor, sheets: sheets);
      }
    }
    final box = svgViewBox(arena, root);
    double? attribute(int name) {
      final raw = arena.attribute(root, name);
      if (raw == null || raw.trim().endsWith('%')) return null;
      return _leadingNumber(raw);
    }

    final declaredWidth = attribute(Atoms.width);
    final declaredHeight = attribute(Atoms.height);
    double width;
    double height;
    switch ((declaredWidth, declaredHeight, box)) {
      case (final w?, final h?, _):
        width = w;
        height = h;
      case (final w?, null, (final bw, final bh)):
        width = w;
        height = w * bh / bw;
      case (null, final h?, (final bw, final bh)):
        height = h;
        width = h * bw / bh;
      case (null, null, (final bw, final bh)):
        width = bw;
        height = bh;
      default:
        width = declaredWidth ?? 300;
        height = declaredHeight ?? 150;
    }
    return SvgParsedDocument._(
      arena: arena,
      root: root,
      pool: pool,
      engine: engine,
      cascade: cascade,
      instances: instances,
      width: width,
      height: height,
      sized: declaredWidth != null || declaredHeight != null,
      rasterizes: rasterizes,
      filters: filters,
      mayShowPictures: mayShowPictures,
      mayHaveText: mayHaveText,
      mayBlend: mayBlend,
      customProperties: customProperties,
      paths: paths,
    );
  }

  /// Documents styled by a cascade since the process started, rather than
  /// from the styles of documents like them; for tests and profiling.
  static int cascades = 0;

  /// The number [raw] starts with, after spaces: digits, and a point and
  /// digits; `null` when it starts with none.
  static double? _leadingNumber(String raw) {
    var index = 0;
    while (index < raw.length && isSvgSpace(raw.codeUnitAt(index))) {
      index++;
    }
    final start = index;
    while (index < raw.length && _isDigit(raw.codeUnitAt(index))) {
      index++;
    }
    if (index == start) return null;
    if (index + 1 < raw.length &&
        raw.codeUnitAt(index) == 0x2E &&
        _isDigit(raw.codeUnitAt(index + 1))) {
      index += 2;
      while (index < raw.length && _isDigit(raw.codeUnitAt(index))) {
        index++;
      }
    }
    return double.tryParse(raw.substring(start, index));
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  /// Whether a `<style>` of [type] is CSS: one of another type is not
  /// read, as in Chrome.
  static bool _isCss(String? type) {
    if (type == null) return true;
    final name = type.split(';').first.trim().toLowerCase();
    return name.isEmpty || name == 'text/css';
  }
}
