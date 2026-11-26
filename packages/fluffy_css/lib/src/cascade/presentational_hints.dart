import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/auto_direction.dart';
import 'package:fluffy_css/src/values/css_color.dart';

/// The styling old HTML attributes ask for, as CSS the cascade treats like an
/// author rule of zero specificity: `bgcolor`, `width`, `align`, `valign`,
/// `cellpadding`, `cellspacing`, `border`, `nowrap`, `text`, `clear` on
/// `<br>`, `<font>`, `dir`, and `multiple` or `size` on a `<select>`.
final class PresentationalHints {
  /// The hints of an HTML page: its old attributes and those of the SVG in
  /// it.
  PresentationalHints(AtomTable atoms) : this._(atoms, const _PageHints());

  /// The hints of an SVG document shown on its own: its presentation
  /// attributes, `dir` and `lang`. An app that styles only such documents
  /// leaves the HTML attributes' code out.
  PresentationalHints.svg(AtomTable atoms) : this._(atoms, null);

  PresentationalHints._(AtomTable atoms, this._page)
    : _bgcolor = atoms.intern('bgcolor'),
      _hspace = atoms.intern('hspace'),
      _vspace = atoms.intern('vspace'),
      _frameborder = atoms.intern('frameborder'),
      _object = atoms.intern('object'),
      _align = atoms.intern('align'),
      _valign = atoms.intern('valign'),
      _clear = atoms.intern('clear'),
      _cellpadding = atoms.intern('cellpadding'),
      _cellspacing = atoms.intern('cellspacing'),
      _border = atoms.intern('border'),
      _nowrap = atoms.intern('nowrap'),
      _text = atoms.intern('text'),
      _colorAttr = atoms.intern('color'),
      _face = atoms.intern('face'),
      _size = atoms.intern('size'),
      _multiple = atoms.intern('multiple'),
      _font = atoms.intern('font'),
      _tbody = atoms.intern('tbody'),
      _thead = atoms.intern('thead'),
      _tfoot = atoms.intern('tfoot'),
      _caption = atoms.intern('caption'),
      _dir = atoms.intern('dir'),
      _lang = atoms.intern('lang'),
      _bdi = atoms.intern('bdi'),
      _bdo = atoms.intern('bdo'),
      _svg = atoms.intern('svg'),
      _svgTags = {
        for (final name in const [
          'svg',
          'g',
          'path',
          'circle',
          'ellipse',
          'rect',
          'line',
          'polyline',
          'polygon',
          'use',
          'text',
          'tspan',
          'symbol',
          'lineargradient',
          'radialgradient',
          'stop',
          'clippath',
          'mask',
          'image',
          'defs',
          'marker',
          'a',
          'switch',
          'pattern',
          'filter',
          'textpath',
          'foreignobject',
          'feblend',
          'fecolormatrix',
          'fecomponenttransfer',
          'fecomposite',
          'feconvolvematrix',
          'fediffuselighting',
          'fedisplacementmap',
          'fedropshadow',
          'feflood',
          'fegaussianblur',
          'feimage',
          'femerge',
          'femorphology',
          'feoffset',
          'fespecularlighting',
          'fetile',
          'feturbulence',
        ])
          atoms.intern(name),
      },
      _svgAttributes = [
        for (final name in const [
          'fill',
          'stroke',
          'stroke-width',
          'stroke-linecap',
          'stroke-linejoin',
          'stroke-miterlimit',
          'stroke-dasharray',
          'stroke-dashoffset',
          'fill-opacity',
          'stroke-opacity',
          'fill-rule',
          'clip-rule',
          'opacity',
          'stop-color',
          'stop-opacity',
          'text-anchor',
          'clip-path',
          'font-size',
          'font-family',
          'font-weight',
          'font-style',
          'display',
          'visibility',
          'color',
          'letter-spacing',
          'word-spacing',
          'text-decoration',
          'font-variant',
          'overflow',
          'marker-start',
          'marker-mid',
          'marker-end',
          'flood-color',
          'flood-opacity',
          'lighting-color',
          'dominant-baseline',
          'alignment-baseline',
          'baseline-shift',
          'paint-order',
          'vector-effect',
          'color-interpolation-filters',
          'image-rendering',
          'text-rendering',
          'shape-rendering',
          'filter',
          'transform-origin',
          'writing-mode',
          'direction',
          'unicode-bidi',
        ])
          (name, atoms.intern(name)),
      ] {
    count++;
  }

  /// Tables made since the process started; for tests and profiling.
  static int count = 0;

  /// The old HTML attributes; `null` for [PresentationalHints.svg].
  final _PageHints? _page;

  final int _bgcolor;
  final int _hspace;
  final int _vspace;
  final int _frameborder;
  final int _object;
  final int _align;
  final int _valign;
  final int _clear;
  final int _cellpadding;
  final int _cellspacing;
  final int _border;
  final int _nowrap;
  final int _text;
  final int _colorAttr;
  final int _face;
  final int _size;
  final int _multiple;
  final int _font;
  final int _tbody;
  final int _thead;
  final int _tfoot;
  final int _caption;
  final int _dir;
  final int _lang;
  final int _bdi;
  final int _bdo;
  final int _svg;
  final Set<int> _svgTags;
  final List<(String, int)> _svgAttributes;

  /// The `writing-mode` of an SVG attribute, whose SVG 1.1 values Chrome
  /// takes as the CSS ones they stand for.
  static String _writingMode(String value) =>
      switch (value.trim().toLowerCase()) {
        'tb' || 'tb-rl' => 'vertical-rl',
        'lr' || 'lr-tb' || 'rl' || 'rl-tb' => 'horizontal-tb',
        final other => other.replaceAll(';', ''),
      };

  /// Where each attribute of [_svgAttributes] stands in it, by name atom.
  late final Map<int, int> _svgAttributeIndex = {
    for (var index = 0; index < _svgAttributes.length; index++)
      _svgAttributes[index].$2: index,
  };

  /// The presentation attributes of the element being read: their index in
  /// [_svgAttributes] and their slot, in that order.
  final Int32List _svgFoundIndex = Int32List(64);
  final Int32List _svgFoundSlot = Int32List(64);

  /// [filter] with the bare numbers of its `drop-shadow()` lengths in
  /// pixels, as Chrome takes them in an SVG attribute; those of `blur()`
  /// it does not take there either.
  static String _filterUnits(String filter) => filter.replaceAllMapped(
    _lengthFunction,
    (match) {
      final name = match.group(1) ?? '';
      var depth = 0;
      final arguments = StringBuffer();
      final inner = match.group(2) ?? '';
      for (final token in RegExp(r'[()]|[^()\s,]+|[\s,]+').allMatches(inner)) {
        final text = token.group(0) ?? '';
        if (text == '(') depth++;
        if (text == ')') depth--;
        final bare = depth == 0 && _bareNumber.hasMatch(text) && text != '0';
        arguments.write(switch (bare) {
          true => '${text}px',
          false => text,
        });
      }
      return '$name($arguments)';
    },
  );
  static final RegExp _lengthFunction = RegExp(
    r'(drop-shadow)\(((?:[^()]|\([^()]*\))*)\)',
  );

  /// [value] with each number that has no unit in pixels, as an SVG
  /// attribute such as `transform-origin="50 50"` takes them.
  static String _bareNumbersInPixels(String value) => value
      .trim()
      .split(RegExp(r'\s+'))
      .map(
        (word) => switch (_bareNumber.hasMatch(word) && word != '0') {
          true => '${word}px',
          false => word,
        },
      )
      .join(' ');

  static const Set<String> _unitlessLengths = {
    'font-size',
    'letter-spacing',
    'word-spacing',
    'baseline-shift',
  };
  static final RegExp _bareNumber = RegExp(
    r'^\s*[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?\s*$',
  );

  static final RegExp _dimension = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(%?)');
  static final RegExp _bareHex = RegExp(r'^[0-9a-fA-F]{6}$');

  /// The declarations for [node], or `null` when its attributes ask for none.
  String? cssFor(DocumentArena arena, int node) {
    final tag = arena.tagAtom[node];
    // A cell with no attributes of its own still takes the table's
    // `cellpadding` and `border`.
    final isCell = tag == Atoms.td || tag == Atoms.th;
    final isBdi = tag == _bdi;
    if (arena.firstAttr[node] == DocumentArena.noNode && !isCell && !isBdi) {
      return null;
    }
    final out = StringBuffer();
    _direction(arena, node, tag, out);
    _locale(arena, node, out);
    if (_svgTags.contains(tag)) {
      _svgCss(arena, node, tag, out);
    } else {
      _page?.css(this, arena, node, tag, out);
    }
    return switch (out.isEmpty) {
      true => null,
      false => out.toString(),
    };
  }

  /// The presentation attributes of the SVG element [node], named [tag].
  void _svgCss(DocumentArena arena, int node, int tag, StringBuffer out) {
    if (tag == _svg) {
      _svgLength(arena, node, Atoms.width, 'width', out);
      _svgLength(arena, node, Atoms.height, 'height', out);
    }
    // One walk over the element's attributes, not one lookup for each
    // of the dozens of presentation attributes; the declarations keep
    // the order of [_svgAttributes].
    var found = 0;
    for (
      var slot = arena.firstAttr[node];
      slot != DocumentArena.noNode;
      slot = arena.attrNext[slot]
    ) {
      final index = _svgAttributeIndex[arena.attrName[slot]];
      if (index == null || found == _svgFoundIndex.length) continue;
      // Kept sorted as found: an element has a handful.
      var at = found++;
      while (at > 0 && _svgFoundIndex[at - 1] > index) {
        _svgFoundIndex[at] = _svgFoundIndex[at - 1];
        _svgFoundSlot[at] = _svgFoundSlot[at - 1];
        at--;
      }
      _svgFoundIndex[at] = index;
      _svgFoundSlot[at] = slot;
    }
    for (var at = 0; at < found; at++) {
      final (name, _) = _svgAttributes[_svgFoundIndex[at]];
      final value = arena.attributeAt(_svgFoundSlot[at]);
      if (value.isEmpty) continue;
      final clean = switch (name) {
        'filter' => _filterUnits(value.replaceAll(';', '')),
        'transform-origin' => _bareNumbersInPixels(
          value.replaceAll(';', ''),
        ),
        'writing-mode' => _writingMode(value),
        _ => value.replaceAll(';', ''),
      };
      // SVG lengths without a unit are user units, pixels in CSS.
      final needsUnit =
          _unitlessLengths.contains(name) && _bareNumber.hasMatch(clean);
      out.write(switch (needsUnit) {
        true => '$name:${clean.trim()}px;',
        false => '$name:$clean;',
      });
    }
  }

  /// The old HTML attributes of [node], named [tag].
  void _pageCss(DocumentArena arena, int node, int tag, StringBuffer out) {
    switch (tag) {
      case Atoms.body:
        _color(arena, node, _bgcolor, 'background-color', out);
        _color(arena, node, _text, 'color', out);
      case Atoms.table:
        _length(arena, node, Atoms.width, 'width', out);
        _length(arena, node, Atoms.height, 'height', out);
        _color(arena, node, _bgcolor, 'background-color', out);
        if (_number(arena, node, _cellspacing) case final spacing?) {
          out.write('border-spacing:${spacing}px;');
        }
        if (_number(arena, node, _border) case final border? when border > 0) {
          // Drawn in the colour around it, shaded as a colour of its own
          // is, not from the gray a currentcolor 3D border is, as Chrome.
          out.write(
            'border-width:${border}px;border-style:outset;'
            'border-color:inherit;',
          );
        }
        // `left` and `right` float the table, as Chrome maps them.
        switch (arena.attribute(node, _align)?.trim().toLowerCase()) {
          case 'center' || 'middle':
            out.write('margin-left:auto;margin-right:auto;');
          case final side? when side == 'left' || side == 'right':
            out.write('float:$side;');
        }
      case Atoms.td || Atoms.th:
        _length(arena, node, Atoms.width, 'width', out);
        _length(arena, node, Atoms.height, 'height', out);
        _color(arena, node, _bgcolor, 'background-color', out);
        _textAlign(arena, node, out);
        _verticalAlign(arena, node, out);
        if (arena.attribute(node, _nowrap) != null) {
          out.write('white-space:nowrap;');
        }
        final table = _tableOf(arena, node);
        if (table != DocumentArena.noNode) {
          if (_number(arena, table, _cellpadding) case final padding?) {
            out.write('padding:${padding}px;');
          }
          if (_number(arena, table, _border) case final border?
              when border > 0) {
            out.write('border:1px inset;border-color:inherit;');
          }
        }
      case Atoms.col || Atoms.colgroup:
        // A relative width such as `2*` sets nothing, as in Chrome.
        if (arena.attribute(node, Atoms.width)?.contains('*') != true) {
          _length(arena, node, Atoms.width, 'width', out);
        }
      case Atoms.tr:
        _length(arena, node, Atoms.height, 'height', out);
        _color(arena, node, _bgcolor, 'background-color', out);
        _textAlign(arena, node, out);
        _verticalAlign(arena, node, out);
      case Atoms.iframe:
        _embedded(arena, node, out);
        _frameBorder(arena, node, out);
      case Atoms.img || Atoms.embed:
        _embedded(arena, node, out);
      case Atoms.input
          when arena.attribute(node, Atoms.typeAttr)?.trim().toLowerCase() ==
              'image':
        _embedded(arena, node, out);
      case Atoms.hr:
        _length(arena, node, Atoms.width, 'width', out);
      case Atoms.select:
        // A select shown as a list box stands its bottom on the text bottom
        // of its line, as Chrome's default sheet places it.
        final rows = int.tryParse(arena.attribute(node, _size) ?? '');
        final listBox =
            arena.attribute(node, _multiple) != null ||
            (rows != null && rows > 1);
        if (listBox) out.write('vertical-align:text-bottom;');
      case Atoms.ol || Atoms.ul || Atoms.li:
        _listType(arena, node, arena.tagAtom[node], out);
      case Atoms.br:
        switch (arena.attribute(node, _clear)?.trim().toLowerCase()) {
          case 'all' || 'both':
            out.write('clear:both;');
          case final side? when side == 'left' || side == 'right':
            out.write('clear:$side;');
        }
      case Atoms.div ||
          Atoms.p ||
          Atoms.h1 ||
          Atoms.h2 ||
          Atoms.h3 ||
          Atoms.h4 ||
          Atoms.h5 ||
          Atoms.h6:
        _textAlign(arena, node, out);
      default:
        if (tag == _object) _embedded(arena, node, out);
        if (tag == _tbody || tag == _thead || tag == _tfoot) {
          _length(arena, node, Atoms.height, 'height', out);
          _color(arena, node, _bgcolor, 'background-color', out);
          _textAlign(arena, node, out);
          _verticalAlign(arena, node, out);
        } else if (tag == _caption) {
          _textAlign(arena, node, out);
        } else if (tag == _font) {
          _color(arena, node, _colorAttr, 'color', out);
          if (arena.attribute(node, _face) case final face?
              when face.isNotEmpty) {
            out.write('font-family:${face.replaceAll(';', '')};');
          }
          if (arena.attribute(node, _size) case final size?) {
            final keyword = _fontSize(size);
            if (keyword != null) out.write('font-size:$keyword;');
          }
        }
    }
  }

  /// The `dir` attribute as Chrome's default sheet has it: the direction it
  /// names, or for `auto` and a `<bdi>` without one the direction of the
  /// first strong character of its text, with its content isolated from the
  /// text around it (`<bdo>` overrides the order inside instead).
  void _direction(DocumentArena arena, int node, int tag, StringBuffer out) {
    final value = arena.attribute(node, _dir)?.trim().toLowerCase();
    final named = switch (value) {
      'ltr' => 'ltr',
      'rtl' => 'rtl',
      'auto' => _auto(arena, node),
      _ => switch (tag == _bdi) {
        true => _auto(arena, node),
        false => null,
      },
    };
    if (named == null) return;
    final isolation = switch (tag == _bdo) {
      true => 'isolate-override',
      false => 'isolate',
    };
    out.write('direction:$named;unicode-bidi:$isolation;');
  }

  /// The language a `lang` attribute names, as Chrome maps it to
  /// `-webkit-locale`: an empty one is no language.
  void _locale(DocumentArena arena, int node, StringBuffer out) {
    final value = arena.attribute(node, _lang)?.trim();
    if (value == null) return;
    if (value.isEmpty) {
      out.write('-webkit-locale:auto;');
      return;
    }
    final escaped = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    out.write('-webkit-locale:"$escaped";');
  }

  String _auto(DocumentArena arena, int node) =>
      switch (AutoDirection.ofText(arena, node, _dir, _bdi)) {
        AutoDirection.rtl => 'rtl',
        _ => 'ltr',
      };

  int _tableOf(DocumentArena arena, int cell) {
    var node = arena.parentIdx[cell];
    while (node != DocumentArena.noNode) {
      final tag = arena.tagAtom[node];
      if (tag == Atoms.table) return node;
      if (tag != Atoms.tr && tag != _tbody && tag != _thead && tag != _tfoot) {
        return DocumentArena.noNode;
      }
      node = arena.parentIdx[node];
    }
    return DocumentArena.noNode;
  }

  void _color(
    DocumentArena arena,
    int node,
    int attribute,
    String property,
    StringBuffer out,
  ) {
    final raw = arena.attribute(node, attribute)?.trim();
    if (raw == null || raw.isEmpty) return;
    final value = switch (_bareHex.hasMatch(raw)) {
      true => '#$raw',
      false => raw,
    };
    if (CssColor.parse(value) == null) return;
    out.write('$property:$value;');
  }

  void _length(
    DocumentArena arena,
    int node,
    int attribute,
    String property,
    StringBuffer out,
  ) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return;
    final match = _dimension.firstMatch(raw);
    if (match == null) return;
    final unit = switch (match.group(2) == '%') {
      true => '%',
      false => 'px',
    };
    out.write('$property:${match.group(1)}$unit;');
  }

  /// [attribute] as [property] when it is a percentage.
  void _percentage(
    DocumentArena arena,
    int node,
    int attribute,
    String property,
    StringBuffer out,
  ) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return;
    final match = _dimension.firstMatch(raw);
    if (match == null || match.group(2) != '%') return;
    out.write('$property:${match.group(1)}%;');
  }

  /// The `width` or `height` of an `<svg>`, a presentation attribute any
  /// length or percentage may fill, a bare number in pixels.
  void _svgLength(
    DocumentArena arena,
    int node,
    int attribute,
    String property,
    StringBuffer out,
  ) {
    final raw = arena.attribute(node, attribute)?.trim().toLowerCase();
    if (raw == null) return;
    final match = _svgDimension.firstMatch(raw);
    if (match == null) return;
    final unit = switch (match.group(2) ?? '') {
      '' => 'px',
      final written => written,
    };
    out.write('$property:${match.group(1)}$unit;');
  }

  static final RegExp _svgDimension = RegExp(
    r'^(\d*\.?\d+(?:e[+-]?\d+)?)(%|[a-z]*)$',
  );

  int? _number(DocumentArena arena, int node, int attribute) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return null;
    final match = _dimension.firstMatch(raw);
    if (match == null) return null;
    return double.parse(match.group(1) ?? '0').round();
  }

  /// `align`, `hspace` and `vspace` of a picture or an embedded object:
  /// `left` and `right` float it, the others align it in its line, as
  /// Chrome reads them. A `width` or `height` that is a percentage is its
  /// CSS width or height (one in pixels sizes the box as its natural size
  /// does, see ReplacedSizes).
  void _embedded(DocumentArena arena, int node, StringBuffer out) {
    _percentage(arena, node, Atoms.width, 'width', out);
    _percentage(arena, node, Atoms.height, 'height', out);
    final align = arena.attribute(node, _align)?.trim().toLowerCase();
    switch (align) {
      case 'left' || 'right':
        out.write('float:$align;');
      case 'absmiddle' || 'abscenter' || 'center':
        out.write('vertical-align:middle;');
      case 'absbottom':
        out.write('vertical-align:bottom;');
      case 'top':
        out.write('vertical-align:top;');
      case 'bottom' || 'baseline':
        out.write('vertical-align:baseline;');
      case 'texttop':
        out.write('vertical-align:text-top;');
    }
    if (_number(arena, node, _hspace) case final space?) {
      out.write('margin-left:${space}px;margin-right:${space}px;');
    }
    if (_number(arena, node, _vspace) case final space?) {
      out.write('margin-top:${space}px;margin-bottom:${space}px;');
    }
  }

  /// The `type` attribute of a list or list item as Chrome maps it to
  /// `list-style-type`: `1`, `a`, `A`, `i` and `I`, told apart by case, on
  /// an `<ol>` or `<li>`; `disc`, `circle` and `square` on a `<ul>` or
  /// `<li>`.
  void _listType(DocumentArena arena, int node, int tag, StringBuffer out) {
    final type = arena.attribute(node, Atoms.typeAttr)?.trim();
    if (type == null || type.isEmpty) return;
    final numbered = switch (type) {
      '1' => 'decimal',
      'a' => 'lower-alpha',
      'A' => 'upper-alpha',
      'i' => 'lower-roman',
      'I' => 'upper-roman',
      _ => null,
    };
    if (numbered != null && tag != Atoms.ul) {
      out.write('list-style-type:$numbered;');
      return;
    }
    if (tag == Atoms.ol) return;
    final shape = type.toLowerCase();
    switch (shape) {
      case 'disc' || 'circle' || 'square':
        out.write('list-style-type:$shape;');
    }
  }

  /// An iframe's `frameborder` that is no whole number other than 0 takes
  /// its border away, "yes" as well as "no", as in Chrome.
  void _frameBorder(DocumentArena arena, int node, StringBuffer out) {
    final raw = arena.attribute(node, _frameborder);
    if (raw == null) return;
    if ((int.tryParse(raw.trim()) ?? 0) == 0) out.write('border-width:0px;');
  }

  void _textAlign(DocumentArena arena, int node, StringBuffer out) {
    final raw = arena.attribute(node, _align)?.trim().toLowerCase();
    if (raw == null) return;
    // As in Chrome, the attribute aligns blocks inside as well as text.
    switch (raw) {
      case 'left' || 'right':
        out.write('text-align:-webkit-$raw;');
      case 'center' || 'middle':
        out.write('text-align:-webkit-center;');
      case 'justify':
        out.write('text-align:justify;');
    }
  }

  void _verticalAlign(DocumentArena arena, int node, StringBuffer out) {
    final raw = arena.attribute(node, _valign)?.trim().toLowerCase();
    if (raw == null) return;
    switch (raw) {
      case 'top' || 'middle' || 'bottom' || 'baseline':
        out.write('vertical-align:$raw;');
    }
  }

  String? _fontSize(String raw) {
    final text = raw.trim();
    final number = int.tryParse(text.replaceFirst('+', ''));
    if (number == null) return null;
    final level = switch (text.startsWith('+') || text.startsWith('-')) {
      true => 3 + number,
      false => number,
    };
    return switch (level.clamp(1, 7)) {
      1 => 'x-small',
      2 => 'small',
      3 => 'medium',
      4 => 'large',
      5 => 'x-large',
      6 => 'xx-large',
      _ => 'xxx-large',
    };
  }
}

/// The hints of old HTML attributes, which [PresentationalHints.svg] has
/// none of.
final class _PageHints {
  const _PageHints();

  void css(
    PresentationalHints hints,
    DocumentArena arena,
    int node,
    int tag,
    StringBuffer out,
  ) => hints._pageCss(arena, node, tag, out);
}
