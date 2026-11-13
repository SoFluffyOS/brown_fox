import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/replaced.dart';

/// Where the marker of a list item sits and how much room it takes. Markers
/// whose shape is drawn, not typeset, are the only ones that can be inside.
abstract final class ListMarker {
  /// The `list-style-type` keyword of [style], or `-1` for a string.
  static int typeOf(ComputedStyle style) =>
      switch (style.kindOf(Prop.listStyleType)) {
        ValueKind.atom => -1,
        _ => style.keywordOf(Prop.listStyleType),
      };

  /// The text of a string `list-style-type`, unquoted, or `null`.
  static String? stringOf(ComputedStyle style, AtomTable atoms) {
    final atom = style.rawAtom(Prop.listStyleType);
    if (atom < 0) return null;
    return unquote(atoms.resolve(atom));
  }

  /// The value of the CSS string [quoted], escapes read.
  static String unquote(String quoted) {
    if (quoted.length < 2) return quoted;
    final body = quoted.substring(1, quoted.length - 1);
    final buffer = StringBuffer();
    for (var index = 0; index < body.length; index++) {
      final char = body[index];
      if (char != r'\' || index + 1 >= body.length) {
        buffer.write(char);
        continue;
      }
      var end = index + 1;
      while (end < body.length && end - index <= 6 && _isHex(body[end])) {
        end++;
      }
      if (end == index + 1) {
        buffer.write(body[end]);
        index = end;
        continue;
      }
      final code = int.parse(body.substring(index + 1, end), radix: 16);
      buffer.writeCharCode(switch (code == 0 || code > 0x10FFFF) {
        true => 0xFFFD,
        false => code,
      });
      final spaceAfter = end < body.length && body[end] == ' ';
      index = switch (spaceAfter) {
        true => end,
        false => end - 1,
      };
    }
    return buffer.toString();
  }

  static bool _isHex(String char) {
    final unit = char.codeUnitAt(0);
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x46) ||
        (unit >= 0x61 && unit <= 0x66);
  }

  /// The address in the `list-style-image` of [style], or `null` for none
  /// or a picture that is not a `url()`.
  static String? imageOf(ComputedStyle style, AtomTable atoms) {
    final atom = style.rawAtom(Prop.listStyleImage);
    if (atom < 0) return null;
    final raw = atoms.resolve(atom).trim();
    if (!raw.toLowerCase().startsWith('url(') || !raw.endsWith(')')) {
      return null;
    }
    var inner = raw.substring(4, raw.length - 1).trim();
    final quoted =
        inner.length >= 2 && (inner.startsWith('"') || inner.startsWith("'"));
    if (quoted) inner = inner.substring(1, inner.length - 1);
    if (inner.isEmpty) return null;
    return inner;
  }

  /// The room a picture marker leaves after it, as Chrome sets it.
  static const double imageGap = 7;

  /// The natural size of the `list-style-image` picture of [style], once
  /// [replaced] has it: an SVG file, or a bitmap by its original's size,
  /// whose arrival [replaced] is told lays the page out again.
  static ui.Size? imageSize(
    ReplacedSizes replaced,
    ComputedStyle style,
    AtomTable atoms,
  ) {
    final url = imageOf(style, atoms);
    if (url == null) return null;
    if (replaced.svgForUrl(url) case final vector?) {
      return ui.Size(vector.width, vector.height);
    }
    replaced.layoutUsesUrl(url);
    return replaced.naturalSizeForUrl(url);
  }

  /// Whether [style] asks for a picture marker inside the first line.
  static bool hasInsideImage(ComputedStyle style) =>
      style.keywordOf(Prop.listStylePosition) == Kw.inside &&
      style.rawAtom(Prop.listStyleImage) >= 0;

  /// The room an inside marker of [style] takes at the start of the first
  /// line: its picture and [imageGap] once [replaced] has it, or the
  /// symbol's, in the [marker] style whose font reaches [ascent] above the
  /// baseline.
  static double insideRoom(
    ReplacedSizes replaced,
    ComputedStyle style,
    AtomTable atoms, {
    required ComputedStyle marker,
    required double ascent,
  }) {
    if (hasInsideImage(style)) {
      if (imageSize(replaced, style, atoms) case final size?) {
        return size.width + imageGap;
      }
    }
    return switch (isInside(style)) {
      true => insideAdvance(style, marker, ascent),
      false => 0,
    };
  }

  /// [insideRoom] for the list item [node] of [style] laid out by [engine],
  /// in the style its `::marker` rule gives the marker; none when that
  /// rule's content is empty, `none` or white space.
  static double insideRoomOf(
    LayoutEngine engine,
    int node,
    ComputedStyle style,
  ) {
    final rule = engine.styles.markerOf(node);
    // A content of nothing shows nothing, and takes no room.
    if (rule?.content case final content? when content.trim().isEmpty) {
      return 0;
    }
    final marker = rule?.style ?? style;
    if (insideTextOf(engine, node, style) case final text?) {
      return engine.text.textWidth(marker, text);
    }
    return insideRoom(
      engine.replaced,
      style,
      engine.arena.atoms,
      marker: marker,
      ascent: engine.text.freshBoxes.font(marker).ascent,
    );
  }

  /// Whether a marker of [type] is a drawn symbol.
  static bool isSymbol(int type) => switch (type) {
    Kw.disc || Kw.circle || Kw.square => true,
    Kw.disclosureOpen || Kw.disclosureClosed => true,
    _ => false,
  };

  static bool isDisclosure(int type) =>
      type == Kw.disclosureOpen || type == Kw.disclosureClosed;

  /// Whether [style]'s marker is drawn inside the first line.
  static bool isInside(ComputedStyle style) {
    final inside = style.keywordOf(Prop.listStylePosition) == Kw.inside;
    return inside && isSymbol(typeOf(style));
  }

  /// The width an inside marker of [style] takes from the start of the
  /// first line, in the [marker] style whose font reaches [ascent] above
  /// the baseline, as Chrome measures it: a bullet is a third of the
  /// whole-pixel ascent wide, with a pixel and an em after it.
  static double insideAdvance(
    ComputedStyle style,
    ComputedStyle marker,
    double ascent,
  ) {
    final fontSize = marker.fontSize;
    if (isDisclosure(typeOf(style))) return fontSize * 1.06;
    final symbol = (ascent.round() * 2 ~/ 3 + 1) ~/ 2;
    return fontSize + symbol + 1;
  }

  /// The width a disclosure triangle takes before its text, outside.
  static double outsideDisclosureAdvance(ComputedStyle style) =>
      style.fontSize * 1.06;

  /// [text] with its trailing spaces made no-break, so the paragraph
  /// measures them instead of dropping them at the line end.
  static String keepTrailingSpaces(String text) => text.replaceAllMapped(
    RegExp(r' +$'),
    (match) => '\u00A0' * (match.group(0) ?? '').length,
  );

  /// [text] with each run of spaces made one: Chrome sets the text of an
  /// inside marker as the line's text, an outside one as written.
  static String collapseSpaces(String text) => switch (text.contains('  ')) {
    true => text.replaceAll(_spaces, ' '),
    false => text,
  };

  static final RegExp _spaces = RegExp(' +');

  /// The text of the marker of the list item [node] of [style], laid out
  /// by [engine]: its string, its symbol or its number and a full stop.
  static String textOf(LayoutEngine engine, int node, ComputedStyle style) {
    final type = typeOf(style);
    if (type < 0) {
      return keepTrailingSpaces(stringOf(style, engine.arena.atoms) ?? '');
    }
    switch (type) {
      case Kw.none:
        return '';
      case Kw.disc:
        return '•';
      case Kw.circle:
        return '◦';
      case Kw.square:
        return '▪';
    }
    final index = _ordinal(engine, node);
    // Letters start at 1 and Roman numerals stop at 3999; past them the
    // number is written in digits.
    final alphabetic = index >= 1;
    final roman = index >= 1 && index <= 3999;
    return switch (type) {
      Kw.lowerAlpha ||
      Kw.lowerLatin when alphabetic => '${_alpha(index, false)}.',
      Kw.upperAlpha ||
      Kw.upperLatin when alphabetic => '${_alpha(index, true)}.',
      Kw.lowerGreek => '${lowerGreek(index)}.',
      Kw.decimalLeadingZero => '${decimalLeadingZero(index)}.',
      Kw.lowerRoman when roman => '${_roman(index).toLowerCase()}.',
      Kw.upperRoman when roman => '${_roman(index)}.',
      _ => '$index.',
    };
  }

  /// The number of the list item [node], as Chrome numbers it: its own
  /// `value` attribute or `counter-set` of `list-item`, or its step on from
  /// the item before, the first item taking the list's `start`. The step is
  /// what its `counter-increment` gives `list-item`, else one; a `reversed`
  /// list counts down from its `start`, or from how many items it holds.
  static int _ordinal(LayoutEngine engine, int node) {
    final arena = engine.arena;
    final valueAtom = arena.atoms.intern('value');
    final parent = arena.flatParent(node);
    final reversed =
        parent != DocumentArena.noNode &&
        arena.attribute(parent, arena.atoms.intern('reversed')) != null;
    final step = switch (reversed) {
      true => -1,
      false => 1,
    };
    // The steps of the items after the one whose number is known.
    var steps = 0;
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final counts =
          cursor == node ||
          (arena.isElement(cursor) &&
              engine.style(cursor).display == Kw.listItem);
      if (counts) {
        if (_integer(arena.attribute(cursor, valueAtom)) case final value?) {
          return value + steps;
        }
        final style = engine.style(cursor);
        if (_listItemEntry(engine, style, Prop.counterSet) case final set?) {
          return set + steps;
        }
        steps += _listItemEntry(engine, style, Prop.counterIncrement) ?? step;
      }
      cursor = arena.prevSiblingIdx[cursor];
    }
    return _first(engine, parent, reversed: reversed) - step + steps;
  }

  /// The value the counter property [prop] of [style] gives `list-item`, or
  /// `null` when it does not name it.
  static int? _listItemEntry(
    LayoutEngine engine,
    ComputedStyle style,
    int prop,
  ) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return null;
    final fallback = switch (prop) {
      Prop.counterIncrement => 1,
      _ => 0,
    };
    final raw = engine.arena.atoms.resolve(atom);
    for (final entry in parseCounterEntries(raw, fallback)) {
      if (entry.name == 'list-item') return entry.value;
    }
    return null;
  }

  /// The number of the first item of the list [parent]: its `start`, or
  /// for a `reversed` list without one how many items it holds, else 1.
  static int _first(LayoutEngine engine, int parent, {required bool reversed}) {
    if (parent == DocumentArena.noNode) return 1;
    final arena = engine.arena;
    final start = arena.attribute(parent, arena.atoms.intern('start'));
    if (_integer(start) case final value?) return value;
    if (!reversed) return 1;
    var items = 0;
    var child = arena.flatFirstChild(parent);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child) &&
          engine.style(child).display == Kw.listItem) {
        items++;
      }
      child = arena.flatNextSibling(child);
    }
    return items;
  }

  /// [text] read by the HTML rules for integers: spaces, a sign and the
  /// digits up to the first that is not one; `null` without a digit.
  static int? _integer(String? text) {
    if (text == null) return null;
    var index = 0;
    while (index < text.length && _isHtmlSpace(text.codeUnitAt(index))) {
      index++;
    }
    var negative = false;
    if (index < text.length) {
      switch (text[index]) {
        case '-':
          negative = true;
          index++;
        case '+':
          index++;
      }
    }
    final from = index;
    while (index < text.length &&
        text.codeUnitAt(index) >= 0x30 &&
        text.codeUnitAt(index) <= 0x39) {
      index++;
    }
    if (index == from) return null;
    final value = int.tryParse(text.substring(from, index));
    if (value == null) return null;
    return switch (negative) {
      true => -value,
      false => value,
    };
  }

  static bool _isHtmlSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0C ||
      unit == 0x0D;

  static String _alpha(int index, bool upper) {
    var value = index;
    final buffer = StringBuffer();
    while (value > 0) {
      value--;
      buffer.write(String.fromCharCode(0x61 + value % 26));
      value ~/= 26;
    }
    final text = buffer.toString().split('').reversed.join();
    return switch (upper) {
      true => text.toUpperCase(),
      false => text,
    };
  }

  static String _roman(int index) {
    const numerals = [
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var value = index;
    final buffer = StringBuffer();
    for (final (amount, symbol) in numerals) {
      while (value >= amount) {
        buffer.write(symbol);
        value -= amount;
      }
    }
    return buffer.toString();
  }

  /// The text an inside marker of the list item [node] of [style] sets at
  /// the start of its first line when it is text, not a picture or a drawn
  /// symbol: the `::marker` content, the string, or the number with a full
  /// stop and a space, as Chrome sets it; `null` otherwise.
  static String? insideTextOf(
    LayoutEngine engine,
    int node,
    ComputedStyle style,
  ) {
    if (style.keywordOf(Prop.listStylePosition) != Kw.inside) return null;
    final content = engine.styles.markerOf(node)?.content;
    if (content != null) {
      // White space alone collapses at the start of the line.
      if (content.trim().isEmpty) return null;
      return keepTrailingSpaces(collapseSpaces(content));
    }
    if (imageSize(engine.replaced, style, engine.arena.atoms) != null) {
      return null;
    }
    final type = typeOf(style);
    if (type == Kw.none || isSymbol(type)) return null;
    if (type < 0) {
      final string = stringOf(style, engine.arena.atoms) ?? '';
      if (string.isEmpty) return null;
      return keepTrailingSpaces(collapseSpaces(string));
    }
    final text = textOf(engine, node, style);
    if (text.isEmpty) return null;
    return '$text\u00A0';
  }
}
