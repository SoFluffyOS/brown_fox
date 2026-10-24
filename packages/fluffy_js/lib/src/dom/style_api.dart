import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

String kebabCase(String name) {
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

bool isCssProperty(String kebab) =>
    kebab.startsWith('--') ||
    PropertyTable.idOf(kebab) >= 0 ||
    _shorthands.contains(kebab);

List<(String, String)> readInlineStyle(DomContext ctx, int node) =>
    parseDeclarations(ctx.arena.attribute(node, Atoms.style) ?? '');

/// The `name: value` pairs of a declaration block's [text].
List<(String, String)> parseDeclarations(String text) {
  final result = <(String, String)>[];
  var depth = 0;
  var start = 0;
  String? quote;
  void flush(int end) {
    final part = text.substring(start, end);
    final colon = part.indexOf(':');
    if (colon <= 0) return;
    result.add((
      part.substring(0, colon).trim(),
      part.substring(colon + 1).trim(),
    ));
  }

  for (var index = 0; index < text.length; index++) {
    final char = text[index];
    if (quote != null) {
      if (char == quote) quote = null;
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
    } else if (char == ';' && depth == 0) {
      flush(index);
      start = index + 1;
    }
  }
  flush(text.length);
  return result;
}

/// A declaration block written as text.
String serializeDeclarations(List<(String, String)> declarations) {
  if (declarations.isEmpty) return '';
  return '${declarations.map((d) => '${d.$1}: ${d.$2}').join('; ')};';
}

void writeInlineStyle(
  DomContext ctx,
  int node,
  List<(String, String)> declarations,
) {
  if (declarations.isEmpty) {
    ctx.arena.removeAttribute(node, Atoms.style);
  } else {
    ctx.arena.setAttribute(
      node,
      Atoms.style,
      serializeDeclarations(declarations),
    );
  }
  ctx.changed();
}

/// A declaration block script can read and change: an element's inline
/// style, or the style of a rule in a style sheet.
abstract base class JsStyleBase extends JsObject {
  JsStyleBase(super.proto, this.ctx);

  final DomContext ctx;

  @override
  String get className => 'CSSStyleDeclaration';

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
    final kebab = kebabCase(key);
    if (!isCssProperty(kebab)) return missing;
    return property(kebab);
  }

  @override
  void put(String key, Object? value) {
    final kebab = kebabCase(key);
    if (!isCssProperty(kebab) || key == 'cssText') {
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

  String property(String kebab) {
    for (final (name, value) in declarations().reversed) {
      if (name.toLowerCase() == kebab) {
        return value.replaceAll(RegExp(r'\s*!important$'), '');
      }
    }
    return '';
  }

  String priority(String kebab) {
    for (final (name, value) in declarations().reversed) {
      if (name.toLowerCase() == kebab) {
        return switch (RegExp(r'!important\s*$').hasMatch(value)) {
          true => 'important',
          false => '',
        };
      }
    }
    return '';
  }

  void setProperty(String kebab, String value, {String priority = ''}) {
    final kept = declarations()
        .where((entry) => entry.$1.toLowerCase() != kebab)
        .toList();
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      kept.add((
        kebab,
        switch (priority) {
          'important' => '$trimmed !important',
          _ => trimmed,
        },
      ));
    }
    store(kept);
  }

  String removeProperty(String kebab) {
    final previous = property(kebab);
    store(
      declarations().where((entry) => entry.$1.toLowerCase() != kebab).toList(),
    );
    return previous;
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

  @override
  List<(String, String)> declarations() => readInlineStyle(ctx, node);

  @override
  void store(List<(String, String)> declarations) =>
      writeInlineStyle(ctx, node, declarations);

  @override
  String get text => ctx.arena.attribute(node, Atoms.style) ?? '';

  @override
  set text(String value) {
    ctx.arena.setAttribute(node, Atoms.style, value);
    ctx.changed();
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
  ]);

  final DomContext ctx;
  final int node;

  /// The attribute the tokens live in.
  final int attribute;

  @override
  String get className => 'DOMTokenList';

  List<String> tokens() => [
    for (final token in (ctx.arena.attribute(node, attribute) ?? '').split(
      RegExp(r'\s+'),
    ))
      if (token.isNotEmpty) token,
  ];

  void write(List<String> tokens) {
    ctx.arena.setAttribute(node, attribute, tokens.join(' '));
    ctx.changed();
  }

  @override
  Object? lookup(String key) {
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
  JsDataset(super.proto, this.ctx, this.node);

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
  JsComputedStyle(super.proto, this.ctx, this.node);

  final DomContext ctx;
  final int node;

  @override
  Object? lookup(String key) {
    final own = super.lookup(key);
    if (!identical(own, missing)) return own;
    final kebab = kebabCase(key);
    final id = PropertyTable.idOf(kebab);
    if (id < 0 && !_shorthands.contains(kebab)) return missing;
    return value(kebab);
  }

  String value(String kebab) {
    final styles = ctx.styles;
    if (styles == null || ctx.arena.length <= node) return '';
    final computed = styles.styleOf(node);
    if (kebab == 'width' || kebab == 'height') {
      ctx.environment.ensureLayout();
      final box = ctx.environment.boundingBox(node);
      if (box != null && !computed.isDisplayNone) {
        final size = switch (kebab) {
          'width' => box.width,
          _ => box.height,
        };
        return '${_trim(size)}px';
      }
    }
    final id = PropertyTable.idOf(kebab);
    if (id < 0) return _shorthand(computed, kebab);
    return serialize(ctx.arena.atoms, computed, id);
  }

  String _shorthand(ComputedStyle style, String name) {
    String sides(String prefix, String suffix) => [
      for (final side in const ['top', 'right', 'bottom', 'left'])
        serialize(
          ctx.arena.atoms,
          style,
          PropertyTable.idOf(prefix.isEmpty ? side : '$prefix-$side$suffix'),
        ),
    ].join(' ');
    switch (name) {
      case 'margin':
        return sides('margin', '');
      case 'padding':
        return sides('padding', '');
      case 'border-width':
        return sides('border', '-width');
      case 'overflow':
        return serialize(ctx.arena.atoms, style, Prop.overflowX);
      case 'background':
        return serialize(ctx.arena.atoms, style, Prop.backgroundColor);
    }
    return '';
  }

  static String serialize(AtomTable atoms, ComputedStyle style, int prop) {
    switch (style.kindOf(prop)) {
      case ValueKind.length:
        final percent = style.percentOf(prop);
        final px = style.pxOf(prop);
        if (percent != 0 && px == 0) return '${_trim(percent)}%';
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
        return atoms.resolve(style.numberOf(prop).toInt());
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
    return 'rgba($red, $green, $blue, ${_trim(alpha / 255)})';
  }

  static String _trim(num value) {
    if (value == value.truncate()) return value.truncate().toString();
    return value
        .toStringAsFixed(4)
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
    vm.method(computedProto, 'getPropertyValue', (thisValue, args) {
      final self = thisValue as JsComputedStyle;
      return self.value(vm.toStringValue(argAt(args, 0)).toLowerCase());
    }, arity: 1);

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
        ctx.arena.setAttribute(
          node,
          Atoms.style,
          vm.toStringValue(argAt(args, 0)),
        );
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

  JsComputedStyle computed(int node) =>
      JsComputedStyle(computedProto, ctx, node);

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
    vm.method(
      styleProto,
      'getPropertyValue',
      (thisValue, args) => self(
        thisValue,
      ).property(vm.toStringValue(argAt(args, 0)).toLowerCase()),
      arity: 1,
    );
    vm.method(
      styleProto,
      'getPropertyPriority',
      (thisValue, args) => self(
        thisValue,
      ).priority(vm.toStringValue(argAt(args, 0)).toLowerCase()),
      arity: 1,
    );
    vm.method(
      styleProto,
      'removeProperty',
      (thisValue, args) => self(
        thisValue,
      ).removeProperty(vm.toStringValue(argAt(args, 0)).toLowerCase()),
      arity: 1,
    );
    vm.method(styleProto, 'item', (thisValue, args) {
      final list = self(thisValue).declarations();
      final index = vm.toInteger(argAt(args, 0));
      if (index < 0 || index >= list.length) return '';
      return list[index].$1;
    }, arity: 1);
    vm.accessor(
      styleProto,
      'length',
      (thisValue, _) => self(thisValue).declarations().length,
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
    vm.method(classListProto, 'add', (thisValue, args) {
      final list = self(thisValue);
      final tokens = list.tokens();
      var changed = false;
      for (final argument in args) {
        final token = vm.toStringValue(argument);
        if (token.isEmpty) {
          vm.throwDomError(
            'SyntaxError',
            'The token provided must not be empty.',
          );
        }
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
        if (tokens.remove(vm.toStringValue(argument))) changed = true;
      }
      if (changed) list.write(tokens);
      return undefined;
    }, arity: 1);
    vm.method(classListProto, 'toggle', (thisValue, args) {
      final list = self(thisValue);
      final tokens = list.tokens();
      final token = vm.toStringValue(argAt(args, 0));
      final force = argAt(args, 1);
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
    vm.method(
      classListProto,
      'contains',
      (thisValue, args) =>
          self(thisValue).tokens().contains(vm.toStringValue(argAt(args, 0))),
      arity: 1,
    );
    vm.method(classListProto, 'replace', (thisValue, args) {
      final list = self(thisValue);
      final tokens = list.tokens();
      final index = tokens.indexOf(vm.toStringValue(argAt(args, 0)));
      if (index < 0) return false;
      tokens[index] = vm.toStringValue(argAt(args, 1));
      list.write(tokens);
      return true;
    }, arity: 2);
    vm.method(classListProto, 'item', (thisValue, args) {
      final list = self(thisValue).tokens();
      final index = vm.toInteger(argAt(args, 0));
      if (index < 0 || index >= list.length) return null;
      return list[index];
    }, arity: 1);
    vm.method(classListProto, 'forEach', (thisValue, args) {
      final callback = argAt(args, 0);
      final list = self(thisValue).tokens();
      for (var index = 0; index < list.length; index++) {
        vm.callFunction(callback, undefined, [list[index], index, thisValue]);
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
    classListProto.put('@@iterator', classListProto.lookup('values'));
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
