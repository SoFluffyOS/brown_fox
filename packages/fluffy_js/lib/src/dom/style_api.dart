import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/computed_text.dart';
import 'package:fluffy_js/src/dom/css_property_names.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/longhand_merge.dart';
import 'package:fluffy_js/src/dom/style_animation.dart';
import 'package:fluffy_js/src/dom/style_longhands.dart';
import 'package:fluffy_js/src/dom/token_list.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

final Map<String, String> _kebabNames = {};

/// The CSS name of a style property key: `backgroundColor` to
/// `background-color`. Scripts reuse a few dozen keys, so results are kept.
String kebabCase(String name) {
  final known = _kebabNames[name];
  if (known != null) return known;
  final made = _kebabOf(name);
  if (_kebabNames.length > 4096) _kebabNames.clear();
  return _kebabNames[name] = made;
}

String _kebabOf(String name) {
  if (name == 'cssFloat') return 'float';
  final buffer = StringBuffer();
  for (final unit in name.codeUnits) {
    if (unit >= 0x41 && unit <= 0x5A) {
      buffer
        ..write('-')
        ..writeCharCode(unit + 0x20);
    } else {
      buffer.writeCharCode(unit);
    }
  }
  final text = buffer.toString();
  if (text.startsWith('webkit-') ||
      text.startsWith('moz-') ||
      text.startsWith('ms-')) {
    return '-$text';
  }
  return text;
}

String camelCase(String name) {
  final buffer = StringBuffer();
  var upper = false;
  for (final unit in name.codeUnits) {
    if (unit == 0x2D) {
      upper = true;
      continue;
    }
    buffer.writeCharCode(switch (upper && unit >= 0x61 && unit <= 0x7A) {
      true => unit - 0x20,
      false => unit,
    });
    upper = false;
  }
  return buffer.toString();
}

const Set<String> _shorthands = {
  'margin',
  'padding',
  'border',
  'border-top',
  'border-right',
  'border-bottom',
  'border-left',
  'border-width',
  'border-style',
  'border-color',
  'border-radius',
  'background',
  'flex',
  'flex-flow',
  'gap',
  'overflow',
  'text-decoration',
  'list-style',
  'font',
  'inset',
  'margin-inline',
  'margin-block',
  'padding-inline',
  'padding-block',
  'float',
  'transition',
  'transform',
  'animation',
  'animation-range',
  'scroll-timeline',
  'view-timeline',
  'box-shadow',
  'outline',
  'grid',
  'grid-template-columns',
  'grid-template-rows',
  'filter',
  'user-select',
  'background-image',
  'background-size',
  'background-position',
  'background-repeat',
  'text-shadow',
  'object-fit',
  'white-space',
  'word-break',
  'overflow-wrap',
  'will-change',
  'clip-path',
  'backdrop-filter',
  'transition-duration',
  'transform-origin',
  'aspect-ratio',
  'resize',
};

final Map<String, String> _cssKeys = {};

/// Vendor spellings that name a property under its standard name.
const Set<String> _webkitAliases = {
  'transform',
  'transform-origin',
  'transform-style',
  'transition',
  'transition-property',
  'transition-duration',
  'transition-timing-function',
  'transition-delay',
  'animation',
  'animation-name',
  'animation-duration',
  'animation-timing-function',
  'animation-delay',
  'animation-iteration-count',
  'animation-direction',
  'animation-fill-mode',
  'animation-play-state',
  'box-shadow',
  'border-radius',
  'border-top-left-radius',
  'border-top-right-radius',
  'border-bottom-left-radius',
  'border-bottom-right-radius',
  'box-sizing',
  'filter',
  'backdrop-filter',
  'user-select',
  'flex',
  'flex-direction',
  'flex-wrap',
  'flex-flow',
  'flex-grow',
  'flex-shrink',
  'flex-basis',
  'align-items',
  'align-self',
  'align-content',
  'justify-content',
  'order',
  'perspective',
  'perspective-origin',
  'backface-visibility',
  'appearance',
  'mask',
  'mask-image',
  'mask-position',
  'mask-size',
  'mask-repeat',
  'column-count',
  'column-gap',
  'columns',
};

/// The standard name of [kebab] when it is a vendor spelling of it.
String standardPropertyName(String kebab) {
  if (!kebab.startsWith('-webkit-')) return kebab;
  final rest = kebab.substring(8);
  return switch (_webkitAliases.contains(rest)) {
    true => rest,
    false => kebab,
  };
}

/// The CSS name behind the style object key [key] (`backgroundColor` gives
/// `background-color`), or an empty string when [key] is no CSS property or
/// is `cssText`. Scripts use a few dozen keys, so results are kept.
String cssPropertyOf(String key) {
  final known = _cssKeys[key];
  if (known != null) return known;
  final kebab = kebabCase(key);
  final answer = switch (isCssProperty(kebab) && key != 'cssText') {
    true => kebab,
    false => '',
  };
  if (_cssKeys.length > 4096) _cssKeys.clear();
  return _cssKeys[key] = answer;
}

bool isCssProperty(String kebab) =>
    kebab.startsWith('--') ||
    PropertyTable.idOf(kebab) >= 0 ||
    _shorthands.contains(kebab) ||
    knownCssProperties.contains(kebab);

List<(String, String)> readInlineStyle(DomContext ctx, int node) =>
    parseDeclarations(appliedStyleText(ctx, node));

/// The `style` attribute of [node] as it applies: when the page's policy
/// refuses it, the text that applied before, or empty, as `element.style`
/// then reads in browsers.
String appliedStyleText(DomContext ctx, int node) {
  final text = ctx.arena.attribute(node, Atoms.style) ?? '';
  final gate = ctx.styles?.styleAttributes;
  if (gate == null || text.isEmpty) return text;
  return gate.effective(node, text);
}

/// Sets the `style` attribute of [node] to [text] on behalf of the CSSOM,
/// which the page's policy lets apply.
void _writeStyleText(DomContext ctx, int node, String text) {
  ctx.arena.setAttribute(node, Atoms.style, text);
  ctx.styles?.styleAttributes.wroteByScript(node, text);
}

/// The `name: value` pairs of a declaration block's [text].
List<(String, String)> parseDeclarations(String text) {
  final result = <(String, String)>[];
  final length = text.length;
  var depth = 0;
  var start = 0;
  var quote = 0;
  void flush(int end) {
    final colon = text.indexOf(':', start);
    if (colon <= start || colon >= end) return;
    result.add((
      text.substring(start, colon).trim(),
      text.substring(colon + 1, end).trim(),
    ));
  }

  for (var index = 0; index < length; index++) {
    final unit = text.codeUnitAt(index);
    if (quote != 0) {
      if (unit == 0x5C) index++;
      if (unit == quote) quote = 0;
      continue;
    }
    switch (unit) {
      case 0x22 || 0x27:
        quote = unit;
      case 0x28:
        depth++;
      case 0x29:
        depth--;
      case 0x3B when depth == 0:
        flush(index);
        start = index + 1;
    }
  }
  flush(length);
  return result;
}

/// A declaration block written as text.
String serializeDeclarations(List<(String, String)> written) {
  final count = written.length;
  if (count == 0) return '';
  final declarations = LonghandMerge.apply(
    switch (StyleAnimations.involves(written)) {
      true => StyleAnimations.group(written),
      false => written,
    },
  );
  // Joining by hand beats a buffer for the few declarations an element has.
  if (declarations.length > 12) return _serializeMany(declarations);
  final (firstName, firstValue) = declarations[0];
  var text = '$firstName: $firstValue';
  for (var index = 1; index < declarations.length; index++) {
    final (name, value) = declarations[index];
    text = '$text; $name: $value';
  }
  return '$text;';
}

String _serializeMany(List<(String, String)> declarations) {
  final out = StringBuffer();
  for (var index = 0; index < declarations.length; index++) {
    if (index > 0) out.write('; ');
    final (name, value) = declarations[index];
    out
      ..write(name)
      ..write(': ')
      ..write(value);
  }
  out.write(';');
  return out.toString();
}

void writeInlineStyle(
  DomContext ctx,
  int node,
  List<(String, String)> declarations,
) {
  if (declarations.isEmpty) {
    ctx.arena.removeAttribute(node, Atoms.style);
  } else {
    _writeStyleText(ctx, node, serializeDeclarations(declarations));
  }
  ctx.changed();
}

/// A declaration block script can read and change: an element's inline
/// style, or the style of a rule in a style sheet.
abstract base class JsStyleBase extends JsObject {
  JsStyleBase(super.proto, this.ctx) {
    propShape = Shape.exotic;
  }

  final DomContext ctx;

  @override
  String get className => 'CSSStyleDeclaration';

  /// The rule the declarations belong to; `null` for an element's style.
  JsObject? get parentRule => null;

  /// The declarations now.
  List<(String, String)> declarations();

  /// Replaces the declarations.
  void store(List<(String, String)> declarations);

  String get text => serializeDeclarations(declarations());

  set text(String value) => store(parseDeclarations(value));

  @override
  Object? lookup(String key) {
    final own = super.lookup(key);
    if (!identical(own, missing)) return own;
    final kebab = cssPropertyOf(key);
    if (kebab.isEmpty) {
      final index = int.tryParse(key);
      if (index == null || '$index' != key) return missing;
      final names = longhandNames();
      if (index < 0 || index >= names.length) return missing;
      return names[index];
    }
    return property(kebab);
  }

  /// The longhands the declarations set, in order, as `item()` and
  /// `length` count them.
  List<String> longhandNames() {
    final seen = <String>{};
    final names = <String>[];
    for (final (name, _) in declarations()) {
      for (final longhand in StyleLonghands.namesOf(name.toLowerCase())) {
        if (seen.add(longhand)) names.add(longhand);
      }
    }
    return names;
  }

  @override
  void put(String key, Object? value) {
    final kebab = cssPropertyOf(key);
    if (kebab.isEmpty) {
      super.put(key, value);
      return;
    }
    setProperty(kebab, switch (value) {
      null => '',
      final String text => text,
      final other => ctx.vm.toStringValue(other),
    });
  }

  @override
  bool delete(String key) {
    removeProperty(kebabCase(key));
    return true;
  }

  String property(String name) {
    final kebab = standardPropertyName(name);
    final list = declarations();
    for (var index = list.length - 1; index >= 0; index--) {
      final (name, raw) = list[index];
      final important = _importantAt(raw);
      final value = switch (important < 0) {
        true => raw,
        false => raw.substring(0, important).trimRight(),
      };
      final lower = name.toLowerCase();
      if (lower == kebab) return value;
      // A longhand set through its shorthand, like `marginLeft` after
      // `margin`.
      final part = StyleLonghands.valueOf(lower, value, kebab);
      if (part != null) return part;
    }
    return StyleAnimations.shorthandValue(list, kebab) ?? '';
  }

  String priority(String name) {
    final kebab = standardPropertyName(name);
    final list = declarations();
    for (var index = list.length - 1; index >= 0; index--) {
      final (name, value) = list[index];
      if (name.toLowerCase() != kebab) continue;
      return switch (_importantAt(value) >= 0) {
        true => 'important',
        false => '',
      };
    }
    return switch (StyleAnimations.isImportant(list, kebab)) {
      true => 'important',
      false => '',
    };
  }

  /// Where a trailing `!important` starts in [value], or -1.
  static int _importantAt(String value) {
    const marker = '!important';
    final end = value.trimRight();
    if (!end.endsWith(marker)) return -1;
    return end.length - marker.length;
  }

  void setProperty(String name, String value, {String priority = ''}) {
    final kebab = standardPropertyName(name);
    final trimmed = value.trim();
    // A priority belongs in its own argument; inside the value it makes the
    // value invalid, and the declaration stays as it was.
    if (_importantAt(trimmed) >= 0) return;
    // A value the property does not take leaves the declaration as it was.
    final written = switch (trimmed.isEmpty) {
      true => trimmed,
      false => normalizeValue(kebab, trimmed),
    };
    if (written == null) return;
    final kept = declarations();
    final longhands = switch (expandsShorthands && written.isNotEmpty) {
      true => StyleAnimations.expand(kebab, written),
      false => null,
    };
    // The animation shorthands are kept as their longhands, each set where
    // it stands, or at the end when it is new.
    if (longhands != null) {
      for (final (longhand, text) in longhands) {
        _setInPlace(kept, longhand, text, priority);
      }
      store(kept);
      return;
    }
    if (expandsShorthands &&
        written.isNotEmpty &&
        StyleAnimations.isLonghand(kebab)) {
      _setInPlace(kept, kebab, written, priority);
      store(kept);
      return;
    }
    final place = kept.indexWhere((declared) => declared.$1 == kebab);
    _removeFamily(kept, kebab);
    // A shorthand whose parts are all initial has no text of its own and is
    // kept as its parts.
    final initial = switch (trimmed.isNotEmpty && written.isEmpty) {
      true => SpecifiedValue.initialLonghands(kebab),
      false => null,
    };
    if (initial != null) {
      for (final (longhand, _) in initial) {
        _removeNamed(kept, longhand);
      }
      for (final (longhand, text) in initial) {
        kept.add((longhand, text));
      }
    }
    if (written.isNotEmpty) {
      final entry = (
        kebab,
        switch (priority) {
          'important' => '$written !important',
          _ => written,
        },
      );
      // A property that is set again keeps its place in the block.
      if (place >= 0 && initial == null) {
        kept.insert(place, entry);
      } else {
        kept.add(entry);
      }
    }
    store(kept);
  }

  /// The text [value] is kept as for [kebab], or `null` when it is no value
  /// of that property. A rule's declarations keep what the sheet said.
  String? normalizeValue(String kebab, String value) => value;

  /// Whether the animation shorthands are kept as their longhands, which
  /// needs their values written in full, as [normalizeValue] writes them.
  bool get expandsShorthands => false;

  /// Sets [name] in [list] where it already is, or at the end.
  static void _setInPlace(
    List<(String, String)> list,
    String name,
    String value,
    String priority,
  ) {
    final entry = (
      name,
      StyleAnimations.withPriority(value, important: priority == 'important'),
    );
    final at = list.indexWhere((declared) => declared.$1 == name);
    if (at < 0) {
      list.add(entry);
      return;
    }
    list[at] = entry;
  }

  /// Drops [kebab] from [list], and every longhand a shorthand of the
  /// animation family stands for.
  static void _removeFamily(List<(String, String)> list, String kebab) {
    _removeNamed(list, kebab);
    for (final longhand in StyleAnimations.longhands[kebab] ?? const []) {
      _removeNamed(list, longhand);
    }
  }

  String removeProperty(String name) {
    final kebab = standardPropertyName(name);
    final previous = property(kebab);
    final kept = declarations();
    _removeFamily(kept, kebab);
    store(kept);
    return previous;
  }

  /// Drops every declaration of [kebab] from [list], in place.
  static void _removeNamed(List<(String, String)> list, String kebab) {
    var kept = 0;
    for (var index = 0; index < list.length; index++) {
      final entry = list[index];
      final name = entry.$1;
      if (name == kebab || name.toLowerCase() == kebab) continue;
      list[kept++] = entry;
    }
    list.length = kept;
  }

  @override
  List<String> ownKeys() => [
    for (final (name, _) in declarations()) camelCase(name),
  ];
}

/// `element.style`: reads and writes the element's `style` attribute.
final class JsStyleObject extends JsStyleBase {
  JsStyleObject(super.proto, super.ctx, this.node);

  final int node;

  /// What the style attribute held when it was last parsed or written, so a
  /// run of property writes parses the attribute once.
  String? _knownText;
  List<(String, String)> _known = const [];

  @override
  List<(String, String)> declarations() {
    final text = appliedStyleText(ctx, node);
    if (text != _knownText) {
      _known = checkDeclarations(ctx, parseDeclarations(text));
      _knownText = text;
    }
    return List.of(_known);
  }

  /// [parsed] as a browser keeps the declarations of a `style` attribute:
  /// the ones whose property or value is invalid dropped, the rest in their
  /// written form, and a property that is set twice once, by its last value.
  static List<(String, String)> checkDeclarations(
    DomContext ctx,
    List<(String, String)> parsed,
  ) {
    final kept = <(String, String)>[];
    var anyImportant = false;
    for (final (given, raw) in parsed) {
      final custom = given.startsWith('--');
      final name = switch (custom) {
        true => given,
        false => standardPropertyName(given.toLowerCase()),
      };
      final important = JsStyleBase._importantAt(raw);
      final body = switch (important < 0) {
        true => raw,
        false => raw.substring(0, important).trimRight(),
      };
      final value = ctx.specifiedValue.normalize(name, body);
      if (value == null) continue;
      final flagged = important >= 0;
      anyImportant = anyImportant || flagged;
      final initial = switch (value.isEmpty) {
        true => SpecifiedValue.initialLonghands(name),
        false => null,
      };
      if (initial != null) {
        JsStyleBase._removeNamed(kept, name);
        for (final (longhand, text) in initial) {
          JsStyleBase._removeNamed(kept, longhand);
          kept.add((longhand, text));
        }
        continue;
      }
      final parts = StyleAnimations.expand(name, value) ?? [(name, value)];
      for (final (part, text) in parts) {
        _keepLast(kept, part, text, important: flagged);
      }
    }
    if (!anyImportant) return kept;
    // As a browser keeps a block: the properties set without a priority
    // first, then the important ones.
    return [
      for (final declared in kept)
        if (!_isImportant(declared)) declared,
      for (final declared in kept)
        if (_isImportant(declared)) declared,
    ];
  }

  static bool _isImportant((String, String) declared) =>
      JsStyleBase._importantAt(declared.$2) >= 0;

  /// Adds [name] to [kept] as the last word on it: it replaces an earlier
  /// declaration, but a declaration without a priority does not replace an
  /// important one.
  static void _keepLast(
    List<(String, String)> kept,
    String name,
    String value, {
    required bool important,
  }) {
    final earlier = kept.indexWhere((declared) => declared.$1 == name);
    if (earlier >= 0) {
      if (!important && _isImportant(kept[earlier])) return;
      kept.removeAt(earlier);
    }
    if (important) _splitShorthand(kept, name);
    kept.add((name, StyleAnimations.withPriority(value, important: important)));
  }

  /// Writes a shorthand set without a priority that covers the important
  /// longhand [name] as its other longhands, as a browser keeps the block
  /// when the two priorities split it.
  static void _splitShorthand(List<(String, String)> kept, String name) {
    for (var index = 0; index < kept.length; index++) {
      final (shorthand, value) = kept[index];
      if (_isImportant(kept[index])) continue;
      final names = StyleLonghands.namesOf(shorthand);
      if (names.length < 2 || !names.contains(name)) continue;
      final parts = <(String, String)>[];
      for (final longhand in names) {
        if (longhand == name) continue;
        final part = StyleLonghands.valueOf(shorthand, value, longhand);
        if (part == null) return;
        parts.add((longhand, part));
      }
      kept
        ..removeAt(index)
        ..insertAll(index, parts);
      return;
    }
  }

  @override
  String? normalizeValue(String kebab, String value) =>
      ctx.specifiedValue.normalize(kebab, value);

  @override
  bool get expandsShorthands => true;

  @override
  void store(List<(String, String)> declarations) {
    writeInlineStyle(ctx, node, declarations);
    _knownText = appliedStyleText(ctx, node);
    _known = declarations;
  }

  @override
  set text(String value) {
    final checked = checkDeclarations(ctx, parseDeclarations(value));
    if (checked.isEmpty) {
      _writeStyleText(ctx, node, '');
      ctx.changed();
      return;
    }
    store(checked);
  }
}

/// `element.classList`, and `element.part`, a token list over another
/// attribute.
final class JsClassList extends JsObject {
  JsClassList(
    super.proto,
    this.ctx,
    this.node, [
    this.attribute = Atoms.classAttr,
  ]) {
    propShape = Shape.exotic;
  }

  final DomContext ctx;
  final int node;

  /// The attribute the tokens live in.
  final int attribute;

  @override
  String get className => 'DOMTokenList';

  List<String> tokens() =>
      splitTokens(ctx.arena.attribute(node, attribute) ?? '');

  bool contains(String token) =>
      hasToken(ctx.arena.attribute(node, attribute) ?? '', token);

  void write(List<String> tokens) {
    ctx.arena.setAttribute(node, attribute, tokens.join(' '));
    ctx.changed();
  }

  @override
  Object? lookup(String key) {
    final first = key.isEmpty ? 0 : key.codeUnitAt(0);
    final mayBeIndex = (first >= 0x30 && first <= 0x39) || first == 0x2D;
    if (!mayBeIndex) return super.lookup(key);
    final index = int.tryParse(key);
    if (index != null) {
      final list = tokens();
      if (index >= 0 && index < list.length) return list[index];
      return missing;
    }
    return super.lookup(key);
  }
}

/// `element.dataset`: `data-*` attributes under camelCase names.
final class JsDataset extends JsObject {
  JsDataset(super.proto, this.ctx, this.node) {
    propShape = Shape.exotic;
  }

  final DomContext ctx;
  final int node;

  int _atom(String key) => ctx.arena.atoms.intern('data-${kebabCase(key)}');

  @override
  Object? lookup(String key) {
    final value = ctx.arena.attribute(node, _atom(key));
    if (value != null) return value;
    return super.lookup(key);
  }

  @override
  void put(String key, Object? value) {
    ctx.arena.setAttribute(node, _atom(key), ctx.vm.toStringValue(value));
    ctx.changed();
  }

  @override
  bool hasOwn(String key) => ctx.arena.hasAttribute(node, _atom(key));

  @override
  bool delete(String key) {
    ctx.arena.removeAttribute(node, _atom(key));
    ctx.changed();
    return true;
  }

  @override
  List<String> ownKeys() {
    final keys = <String>[];
    var slot = ctx.arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final name = ctx.arena.atoms.resolve(ctx.arena.attrName[slot]);
      if (name.startsWith('data-')) keys.add(camelCase(name.substring(5)));
      slot = ctx.arena.attrNext[slot];
    }
    return keys;
  }
}

/// The result of `getComputedStyle`.
final class JsComputedStyle extends JsObject {
  JsComputedStyle(super.proto, this.ctx, this.node, {this.pseudo = ''}) {
    propShape = Shape.exotic;
  }

  final DomContext ctx;
  final int node;

  /// `::before`, `::after`, or empty for the element itself.
  final String pseudo;

  /// Every longhand, in the order `item()` lists them.
  static final List<String> names = [
    for (final info in PropertyTable.infos)
      if (!info.name.startsWith('-')) info.name,
  ]..sort();

  @override
  void put(String key, Object? value) {
    final kebab = kebabCase(key);
    final isProperty =
        PropertyTable.idOf(kebab) >= 0 || _shorthands.contains(kebab);
    if (isProperty || key == 'cssText') {
      ctx.vm.throwDomError(
        'NoModificationAllowedError',
        "Failed to set the '$key' property on 'CSSStyleDeclaration': These "
            "styles are computed, and therefore the '$key' property is "
            'read-only.',
      );
    }
    super.put(key, value);
  }

  /// The generated box this declaration describes, or the element.
  int get _target {
    if (pseudo == '::backdrop') {
      ctx.styles?.styleOf(node);
      return ctx.styles?.backdropBoxOf(node) ?? DocumentArena.noNode;
    }
    final isPlaceholder =
        pseudo == '::placeholder' || pseudo == '::-webkit-input-placeholder';
    if (isPlaceholder) {
      ctx.styles?.styleOf(node);
      return ctx.styles?.placeholderBoxOf(node) ?? DocumentArena.noNode;
    }
    if (pseudo == '::first-line' || pseudo == ':first-line') {
      ctx.styles?.styleOf(node);
      return ctx.styles?.firstLineBoxOf(node) ?? DocumentArena.noNode;
    }
    final before = switch (pseudo) {
      '::before' || ':before' => true,
      '::after' || ':after' => false,
      _ => null,
    };
    if (before == null) return node;
    // An element styled only now gets its generated boxes now.
    ctx.styles?.styleOf(node);
    return ctx.arena.pseudoOf(node, before: before);
  }

  @override
  Object? lookup(String key) {
    final own = super.lookup(key);
    if (!identical(own, missing)) return own;
    // A vendor spelling such as `webkitTransformStyle` reads its standard
    // property.
    final kebab = standardPropertyName(kebabCase(key));
    final id = PropertyTable.idOf(kebab);
    final named =
        id >= 0 ||
        _shorthands.contains(kebab) ||
        ComputedText.knowsInitial(kebab) ||
        kebab == 'perspective-origin' ||
        ComputedText.isLogical(kebab) ||
        knownCssProperties.contains(kebab);
    if (!named) return _indexed(key);
    return value(kebab);
  }

  Object? _indexed(String key) {
    final index = int.tryParse(key);
    if (index == null || '$index' != key || index < 0) return missing;
    final all = propertyNames();
    if (index >= all.length) return missing;
    return all[index];
  }

  /// Brings styles up to date before a read, as a host does with layout.
  void _refresh() {
    final styles = ctx.styles;
    if (styles == null) return;
    ctx.environment.ensureStyleFor(node);
    // A host without a cascade of its own leaves the restyle here.
    if (ctx.arena.pipelineDirtyMask & DirtyFlags.style != 0) {
      styles.restyleThrough(node);
    }
  }

  /// The properties `item()` and `length` count: every longhand, then the
  /// custom properties the element has.
  List<String> propertyNames() {
    final styles = ctx.styles;
    if (styles == null || ctx.arena.length <= node || !ctx.isConnected(node)) {
      return names;
    }
    _refresh();
    final custom = styles.customPropertyNamesOf(_styledNode);
    if (custom.isEmpty) return names;
    return [...names, ...custom];
  }

  int get _styledNode {
    final target = _target;
    return switch (target == DocumentArena.noNode) {
      true => node,
      false => target,
    };
  }

  String value(String kebab) {
    final styles = ctx.styles;
    if (styles == null || ctx.arena.length <= node) return '';
    // Styles a script just changed apply before it reads them back. The host
    // brings them up to date with layout; without one, restyle here.
    _refresh();
    // A detached element has no computed style in browsers.
    if (!ctx.isConnected(node)) return '';
    if (kebab.startsWith('--')) {
      return styles.customPropertyOf(_styledNode, kebab) ?? '';
    }
    final target = _target;
    final isPlaceholder =
        pseudo == '::placeholder' || pseudo == '::-webkit-input-placeholder';
    if (pseudo.isNotEmpty && !isPlaceholder && kebab == 'content') {
      if (target == DocumentArena.noNode) return 'none';
      final text = ctx.arena.textContent(target);
      return '"${text.replaceAll(r'\\', r'\\\\').replaceAll('"', r'\"')}"';
    }
    final styled = switch (target == DocumentArena.noNode) {
      true => node,
      false => target,
    };
    final computed = styles.styleOf(styled);
    // A backdrop is the size of the viewport, which its element's box is not.
    if (pseudo == '::backdrop' && (kebab == 'width' || kebab == 'height')) {
      final size = switch (kebab) {
        'width' => ctx.environment.viewportWidth,
        _ => ctx.environment.viewportHeight,
      };
      return '${_trim(size)}px';
    }
    if (kebab == 'width' || kebab == 'height') {
      ctx.environment.ensureLayoutFor(node);
      final box = ctx.environment.boundingBox(node);
      if (box != null && !computed.isDisplayNone) {
        // An inline box has no size of its own to resolve to.
        final isBox = pseudo.isNotEmpty || ctx.environment.makesBox(node);
        if (isBox) {
          return '${_trim(_contentSize(node, computed, box, kebab == 'width'))}px';
        }
      }
    }
    final id = PropertyTable.idOf(kebab);
    if (id >= 0 && !computed.isDisplayNone) {
      if (_usedValue(styled, computed, id) case final used?) return used;
      if (_gridTracks(styled, computed, id) case final tracks?) return tracks;
    }
    final parent = ctx.arena.flatParent(styled);
    final text = ComputedText(
      atoms: ctx.arena.atoms,
      style: computed,
      parent: switch (parent > 0 && ctx.arena.isElement(parent)) {
        true => styles.styleOf(parent),
        false => null,
      },
      baseUrl: Uri.tryParse(ctx.baseUrl),
    );
    if (kebab == 'transform-origin' || kebab == 'perspective-origin') {
      ctx.environment.ensureLayoutFor(node);
      final box = ctx.environment.boundingBox(node);
      final prop = PropertyTable.idOf(kebab);
      final raw = switch (prop >= 0 &&
          computed.kindOf(prop) == ValueKind.atom) {
        true => ctx.arena.atoms.resolve(computed.numberOf(prop).toInt()),
        false => '50% 50%',
      };
      // A box that is not rendered has no size to resolve the origin
      // against.
      if (computed.isDisplayNone) return text.origin(raw, null, null);
      return text.origin(
        raw,
        box?.width,
        box?.height,
        edgeOffsets: kebab == 'perspective-origin',
      );
    }
    if (id == Prop.transform && computed.kindOf(id) == ValueKind.atom) {
      if (_boxTransform(node, computed) case final matrix?) return matrix;
    }
    if (id >= 0) return text.longhand(id, kebab);
    if (text.shorthand(kebab) case final written?) return written;
    if (text.physical(kebab) case final side?) return value(side);
    final shorthand = _shorthand(computed, kebab, styled);
    if (shorthand.isNotEmpty) return shorthand;
    return text.unmodeled(kebab);
  }

  /// The matrix of a transform with translations in percentages, which
  /// are of the border box, so layout gives them; `null` for one that
  /// needs no box.
  String? _boxTransform(int node, ComputedStyle computed) {
    final raw = ctx.arena.atoms.resolve(
      computed.numberOf(Prop.transform).toInt(),
    );
    if (!raw.contains('%')) return null;
    ctx.environment.ensureLayoutFor(node);
    final box = ctx.environment.boundingBox(node);
    if (box == null) return null;
    return ComputedValue.transform(
      raw,
      fontSize: computed.fontSize,
      width: box.width,
      height: box.height,
    );
  }

  /// The size `width` or `height` resolves to: that of the border box where
  /// it sizes that, else of the content box inside the padding and borders.
  double _contentSize(int node, ComputedStyle computed, DomBox box, bool wide) {
    if (pseudo.isNotEmpty) {
      return switch (wide) {
        true => box.width,
        false => box.height,
      };
    }
    final (outer, first, second, firstBorder, secondBorder) = switch (wide) {
      true => (
        box.width,
        Prop.paddingLeft,
        Prop.paddingRight,
        Prop.borderLeftWidth,
        Prop.borderRightWidth,
      ),
      false => (
        box.height,
        Prop.paddingTop,
        Prop.paddingBottom,
        Prop.borderTopWidth,
        Prop.borderBottomWidth,
      ),
    };
    if (computed.sizesBorderBox) return outer;
    final padding =
        (ctx.environment.usedLength(node, first) ?? 0) +
        (ctx.environment.usedLength(node, second) ?? 0);
    final borders = computed.pxOf(firstBorder) + computed.pxOf(secondBorder);
    return math.max(0.0, outer - padding - borders);
  }

  /// Whether the computed value of [prop] is one layout still has to
  /// resolve: `auto` or a percentage of a margin, a percentage of a padding,
  /// `auto` or a percentage of the offset of a positioned box.
  static bool _needsLayout(ComputedStyle style, int prop) {
    final isAuto = style.isAuto(prop);
    final isPercent =
        style.kindOf(prop) == ValueKind.length && style.percentOf(prop) != 0;
    switch (prop) {
      case Prop.marginTop ||
          Prop.marginRight ||
          Prop.marginBottom ||
          Prop.marginLeft:
        return isAuto || isPercent;
      case Prop.paddingTop ||
          Prop.paddingRight ||
          Prop.paddingBottom ||
          Prop.paddingLeft:
        return isPercent;
      case Prop.top || Prop.right || Prop.bottom || Prop.left:
        return switch (style.position) {
          Kw.relative || Kw.absolute || Kw.fixed => isAuto || isPercent,
          Kw.sticky => isPercent,
          _ => false,
        };
    }
    return false;
  }

  /// The used value of a margin, padding or offset that is not a plain
  /// length, as a box that is laid out has it, or `null` to read the
  /// computed one.
  String? _usedValue(int styled, ComputedStyle computed, int prop) {
    if (!_needsLayout(computed, prop)) return null;
    ctx.environment.ensureLayoutFor(styled);
    final px = ctx.environment.usedLength(styled, prop);
    if (px == null) return null;
    return '${_trim(px)}px';
  }

  /// The tracks of a grid container written as the sizes they came to, with
  /// the names of the lines between them, or `null` for anything else.
  String? _gridTracks(int styled, ComputedStyle computed, int prop) {
    final isColumns = prop == Prop.gridTemplateColumns;
    if (!isColumns && prop != Prop.gridTemplateRows) return null;
    final display = computed.display;
    if (display != Kw.grid && display != Kw.inlineGrid) return null;
    ctx.environment.ensureLayoutFor(styled);
    final tracks = ctx.environment.gridTracks(styled);
    if (tracks == null) return null;
    final axis = switch (isColumns) {
      true => tracks.columns,
      false => tracks.rows,
    };
    if (axis.sizes.isEmpty) return 'none';
    final parts = <String>[];
    for (var line = 0; line <= axis.sizes.length; line++) {
      if (line < axis.names.length && axis.names[line].isNotEmpty) {
        parts.add('[${axis.names[line].join(' ')}]');
      }
      if (line < axis.sizes.length) parts.add('${_trim(axis.sizes[line])}px');
    }
    return parts.join(' ');
  }

  String _shorthand(ComputedStyle style, String name, int styled) {
    String sides(String prefix, String suffix) {
      final values = [
        for (final side in const ['top', 'right', 'bottom', 'left'])
          _sideValue(
            style,
            PropertyTable.idOf(switch (prefix.isEmpty) {
              true => side,
              false => '$prefix-$side$suffix',
            }),
            styled,
          ),
      ];
      // Written the shortest way, as browsers serialize a box shorthand.
      final [top, right, bottom, left] = values;
      if (left != right) return values.join(' ');
      if (bottom != top) return '$top $right $bottom';
      if (right != top) return '$top $right';
      return top;
    }

    switch (name) {
      case 'margin':
        return sides('margin', '');
      case 'padding':
        return sides('padding', '');
      case 'border-width':
        return sides('border', '-width');
      case 'inset':
        return sides('', '');
      case 'overflow':
        return serialize(ctx.arena.atoms, style, Prop.overflowX);
      case 'background':
        return serialize(ctx.arena.atoms, style, Prop.backgroundColor);
    }
    return '';
  }

  /// One side of a box shorthand, resolved where the box has it.
  String _sideValue(ComputedStyle style, int prop, int styled) {
    if (!style.isDisplayNone) {
      if (_usedValue(styled, style, prop) case final used?) return used;
    }
    return serialize(ctx.arena.atoms, style, prop);
  }

  static String serialize(AtomTable atoms, ComputedStyle style, int prop) {
    switch (style.kindOf(prop)) {
      case ValueKind.length:
        final percent = style.percentOf(prop);
        final px = style.pxOf(prop);
        if (px == MathRegistry.marker) {
          final text = MathRegistry.text(style.numberOf(prop).toInt());
          if (text != null) return text;
        }
        if (percent != 0 && px == 0) return '${_trim(percent)}%';
        if (percent != 0 && _takesPercent(prop)) {
          final sign = switch (px < 0) {
            true => '-',
            false => '+',
          };
          return 'calc(${_trim(percent)}% $sign ${_trim(px.abs())}px)';
        }
        return '${_trim(px)}px';
      case ValueKind.color:
        return _color(style.numberOf(prop).toInt());
      case ValueKind.keyword:
        return Kw.nameOf(style.keywordOf(prop));
      case ValueKind.number:
        return _trim(style.numberOf(prop));
      case ValueKind.auto:
        return 'auto';
      case ValueKind.none:
        return 'none';
      case ValueKind.normal:
        return 'normal';
      case ValueKind.atom:
        final text = atoms.resolve(style.numberOf(prop).toInt());
        // The computed value names all three gestures `manipulation`.
        if (prop == Prop.touchAction && text == 'pan-x pan-y pinch-zoom') {
          return 'manipulation';
        }
        return text;
      case ValueKind.flags:
        final bits = style.numberOf(prop).toInt();
        if (bits == 0) return 'none';
        return [
          if (bits & DecorationLine.underline != 0) 'underline',
          if (bits & DecorationLine.lineThrough != 0) 'line-through',
          if (bits & DecorationLine.overline != 0) 'overline',
        ].join(' ');
    }
    return '';
  }

  static String _color(int argb) {
    final alpha = (argb >> 24) & 0xFF;
    final red = (argb >> 16) & 0xFF;
    final green = (argb >> 8) & 0xFF;
    final blue = argb & 0xFF;
    if (alpha == 255) return 'rgb($red, $green, $blue)';
    return 'rgba($red, $green, $blue, ${_alpha(alpha)})';
  }

  static const Set<String> _percentSizes = {
    'width',
    'height',
    'min-width',
    'min-height',
    'max-width',
    'max-height',
    'top',
    'right',
    'bottom',
    'left',
    'flex-basis',
  };

  /// Whether the length of [prop] may be a percentage with a length added,
  /// which `calc()` then writes.
  static bool _takesPercent(int prop) {
    final name = PropertyTable.infos[prop].name;
    return _percentSizes.contains(name) ||
        name.startsWith('margin-') ||
        name.startsWith('padding-');
  }

  /// The alpha as the fewest decimals that still give back the same eight
  /// bits, as browsers write it: `0.1` for 26 of 255.
  static String _alpha(int alpha) {
    for (final places in const [2, 3]) {
      final written = double.parse((alpha / 255).toStringAsFixed(places));
      if ((written * 255).round() == alpha) return _trim(written);
    }
    return _trim(alpha / 255);
  }

  /// [value] to six significant digits, as Chrome writes a number: a value
  /// exactly between two of them goes to the even one, as `printf` does.
  static String _sixDigits(num value) {
    final rounded = value.toStringAsPrecision(6);
    final exact = value.toStringAsPrecision(21);
    var kept = 0;
    for (var index = 0; index < exact.length; index++) {
      final unit = exact.codeUnitAt(index);
      final isDigit = unit >= 0x30 && unit <= 0x39;
      if (!isDigit) continue;
      if (kept == 0 && unit == 0x30) continue;
      kept++;
      if (kept < 6) continue;
      final rest = exact.substring(index + 1);
      final isTie =
          rest.isNotEmpty &&
          rest.startsWith('5') &&
          rest.substring(1).replaceAll('0', '').isEmpty;
      final isEven = (unit - 0x30).isEven;
      if (isTie && isEven) return exact.substring(0, index + 1);
      return rounded;
    }
    return rounded;
  }

  /// [value] with no more than four decimals and none that are zero.
  static String trim(num value) => _trim(value);

  static String _trim(num value) {
    if (value == value.truncate()) return value.truncate().toString();
    final digits = _sixDigits(value);
    if (digits.contains('e')) return '0';
    return digits
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
}

/// Installs the prototypes behind `style`, `classList`, `dataset` and
/// computed styles.
final class StyleApi {
  StyleApi(this.ctx);

  final DomContext ctx;

  late final JsObject styleProto;
  late final JsObject classListProto;
  late final JsObject datasetProto;
  late final JsObject computedProto;

  final Map<int, JsStyleObject> _styles = {};
  final Map<int, JsClassList> _classLists = {};
  final Map<int, JsClassList> _partLists = {};
  final Map<int, JsDataset> _datasets = {};

  Interpreter get vm => ctx.vm;

  void install() {
    styleProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    classListProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    datasetProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    computedProto = JsObject(styleProto)..hidesFromEnumeration = true;
    for (final entry in {
      'CSSStyleDeclaration': styleProto,
      'DOMTokenList': classListProto,
      'DOMStringMap': datasetProto,
    }.entries) {
      vm.defineConstructor(
        entry.key,
        entry.value,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
    }
    _styleMembers();
    _classListMembers();
    JsComputedStyle computedSelf(Object? value) {
      if (value is JsComputedStyle) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method1(computedProto, 'getPropertyValue', (thisValue, first) {
      final name = vm.toStringValue(first);
      return computedSelf(thisValue).value(switch (name.startsWith('--')) {
        true => name,
        false => name.toLowerCase(),
      });
    }, arity: 1);
    vm.accessor(computedProto, 'length', (thisValue, _) {
      return computedSelf(thisValue).propertyNames().length;
    });
    vm.method1(computedProto, 'item', (thisValue, first) {
      final names = computedSelf(thisValue).propertyNames();
      final index = vm.toInteger(first);
      if (index < 0 || index >= names.length) return '';
      return names[index];
    }, arity: 1);
    vm.method(computedProto, '@@iterator', (thisValue, _) {
      final names = computedSelf(thisValue).propertyNames();
      final arrayIterator = vm.arrayProto.lookup('@@iterator');
      if (arrayIterator is! JsFunction) return undefined;
      return vm.callFunction(arrayIterator, vm.newArray([...names]), const []);
    });
    vm.method1(computedProto, 'getPropertyPriority', (_, _) => '', arity: 1);
    vm.accessor(computedProto, 'cssText', (_, _) => '');
    vm.accessor(computedProto, 'parentRule', (_, _) => null);
    for (final name in const ['setProperty', 'removeProperty']) {
      vm.method(computedProto, name, (thisValue, args) {
        computedSelf(thisValue);
        vm.throwDomError(
          'NoModificationAllowedError',
          "Failed to execute '$name' on 'CSSStyleDeclaration': These styles "
              "are computed, and therefore the '${vm.toStringValue(argAt(args, 0))}' "
              'property is read-only.',
        );
      }, arity: 1);
    }

    final element = ctx.elementProto;
    vm.accessor(
      element,
      'style',
      (thisValue, _) {
        final node = ctx.unwrap(thisValue);
        return _styles.putIfAbsent(
          node,
          () => JsStyleObject(styleProto, ctx, node),
        );
      },
      (thisValue, args) {
        final node = ctx.unwrap(thisValue);
        final style = _styles.putIfAbsent(
          node,
          () => JsStyleObject(styleProto, ctx, node),
        );
        style.put('cssText', argAt(args, 0));
        _writeStyleText(ctx, node, vm.toStringValue(argAt(args, 0)));
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(element, 'classList', (thisValue, _) {
      final node = ctx.unwrap(thisValue);
      return _classLists.putIfAbsent(
        node,
        () => JsClassList(classListProto, ctx, node),
      );
    });
    final partAtom = ctx.arena.atoms.intern('part');
    vm.accessor(
      element,
      'part',
      (thisValue, _) {
        final node = ctx.unwrap(thisValue);
        return _partLists.putIfAbsent(
          node,
          () => JsClassList(classListProto, ctx, node, partAtom),
        );
      },
      (thisValue, args) {
        ctx.arena.setAttribute(
          ctx.unwrap(thisValue),
          partAtom,
          vm.toStringValue(argAt(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(element, 'dataset', (thisValue, _) {
      final node = ctx.unwrap(thisValue);
      return _datasets.putIfAbsent(
        node,
        () => JsDataset(datasetProto, ctx, node),
      );
    });
  }

  JsComputedStyle computed(int node, [String pseudo = '']) =>
      JsComputedStyle(computedProto, ctx, node, pseudo: pseudo.toLowerCase());

  void _styleMembers() {
    JsStyleBase self(Object? value) {
      if (value is JsStyleBase) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(styleProto, 'setProperty', (thisValue, args) {
      self(thisValue).setProperty(
        vm.toStringValue(argAt(args, 0)).toLowerCase(),
        vm.toStringValue(argAt(args, 1)),
        priority: switch (argAt(args, 2)) {
          final String text => text,
          _ => '',
        },
      );
      return undefined;
    }, arity: 2);
    vm.method1(
      styleProto,
      'getPropertyValue',
      (thisValue, first) => self(
        thisValue,
      ).property(vm.toStringValue(first).toLowerCase()),
      arity: 1,
    );
    vm.method1(
      styleProto,
      'getPropertyPriority',
      (thisValue, first) => self(
        thisValue,
      ).priority(vm.toStringValue(first).toLowerCase()),
      arity: 1,
    );
    vm.method1(
      styleProto,
      'removeProperty',
      (thisValue, first) => self(
        thisValue,
      ).removeProperty(vm.toStringValue(first).toLowerCase()),
      arity: 1,
    );
    vm.method1(styleProto, 'item', (thisValue, first) {
      final names = self(thisValue).longhandNames();
      final index = vm.toInteger(first);
      if (index < 0 || index >= names.length) return '';
      return names[index];
    }, arity: 1);
    vm.accessor(
      styleProto,
      'length',
      (thisValue, _) => self(thisValue).longhandNames().length,
    );
    vm.accessor(
      styleProto,
      'parentRule',
      (thisValue, _) => self(thisValue).parentRule,
    );
    vm.accessor(
      styleProto,
      'cssText',
      (thisValue, _) => self(thisValue).text,
      (thisValue, args) {
        self(thisValue).text = vm.toStringValue(argAt(args, 0));
        return undefined;
      },
    );
  }

  void _classListMembers() {
    JsClassList self(Object? value) => value as JsClassList;
    final space = RegExp(r'[ \t\n\f\r]');
    String checked(Object? argument) {
      final token = vm.toStringValue(argument);
      if (token.isEmpty) {
        vm.throwDomError(
          'SyntaxError',
          'The token provided must not be empty.',
        );
      }
      if (space.hasMatch(token)) {
        vm.throwDomError(
          'InvalidCharacterError',
          "The token provided ('$token') contains HTML space characters, "
              'which are not valid in tokens.',
        );
      }
      return token;
    }

    vm.method(classListProto, 'add', (thisValue, args) {
      final list = self(thisValue);
      final tokens = list.tokens();
      var changed = false;
      for (final argument in args) {
        final token = checked(argument);
        if (!tokens.contains(token)) {
          tokens.add(token);
          changed = true;
        }
      }
      if (changed) list.write(tokens);
      return undefined;
    }, arity: 1);
    vm.method(classListProto, 'remove', (thisValue, args) {
      final list = self(thisValue);
      final tokens = list.tokens();
      var changed = false;
      for (final argument in args) {
        if (tokens.remove(checked(argument))) changed = true;
      }
      if (changed) list.write(tokens);
      return undefined;
    }, arity: 1);
    vm.method2(classListProto, 'toggle', (thisValue, first, second) {
      final list = self(thisValue);
      final tokens = list.tokens();
      final token = checked(first);
      final force = second;
      final has = tokens.contains(token);
      final want = switch (force) {
        final value when identical(value, undefined) => !has,
        final value => vm.toBoolean(value),
      };
      if (want && !has) {
        tokens.add(token);
        list.write(tokens);
      }
      if (!want && has) {
        tokens.remove(token);
        list.write(tokens);
      }
      return want;
    }, arity: 1);
    vm.method1(
      classListProto,
      'contains',
      (thisValue, first) => self(thisValue).contains(vm.toStringValue(first)),
      arity: 1,
    );
    vm.method2(classListProto, 'replace', (thisValue, first, second) {
      final list = self(thisValue);
      final tokens = list.tokens();
      final replacement = checked(second);
      final index = tokens.indexOf(checked(first));
      if (index < 0) return false;
      tokens[index] = replacement;
      list.write(tokens);
      return true;
    }, arity: 2);
    vm.method1(classListProto, 'item', (thisValue, first) {
      final list = self(thisValue).tokens();
      final index = vm.toInteger(first);
      if (index < 0 || index >= list.length) return null;
      return list[index];
    }, arity: 1);
    vm.method1(classListProto, 'forEach', (thisValue, first) {
      final callback = first;
      final list = self(thisValue).tokens();
      for (var index = 0; index < list.length; index++) {
        vm.call3(callback, undefined, list[index], index, thisValue);
      }
      return undefined;
    }, arity: 1);
    vm.method(
      classListProto,
      'toString',
      (thisValue, _) => self(thisValue).tokens().join(' '),
    );
    vm.method(
      classListProto,
      'values',
      (thisValue, _) =>
          vm.listIterator(List<Object?>.of(self(thisValue).tokens())),
    );
    vm.alias(classListProto, '@@iterator', 'values');
    vm.method(
      classListProto,
      'keys',
      (thisValue, _) => vm.listIterator([
        for (var index = 0; index < self(thisValue).tokens().length; index++)
          index,
      ]),
    );
    vm.method(classListProto, 'entries', (thisValue, _) {
      final tokens = self(thisValue).tokens();
      return vm.listIterator([
        for (var index = 0; index < tokens.length; index++)
          vm.newArray([index, tokens[index]]),
      ]);
    });
    vm.accessor(
      classListProto,
      'length',
      (thisValue, _) => self(thisValue).tokens().length,
    );
    vm.accessor(
      classListProto,
      'value',
      (thisValue, _) => self(thisValue).tokens().join(' '),
      (thisValue, args) {
        final list = self(thisValue);
        ctx.arena.setAttribute(
          list.node,
          list.attribute,
          vm.toStringValue(argAt(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
  }
}
