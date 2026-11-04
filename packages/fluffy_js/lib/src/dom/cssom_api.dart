import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/css_rules.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/position_try_descriptors.dart';
import 'package:fluffy_js/src/dom/rule_text.dart';
import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/dom/style_property_map.dart';
import 'package:fluffy_js/src/dom/typed_om.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What kind of rule a [JsCssRule] is, numbered as `CSSRule.type`.
enum CssRuleKind {
  style(1),
  charset(2),
  import(3),
  media(4),
  fontFace(5),
  page(6),
  keyframes(7),
  keyframe(8),
  namespace(10),
  supports(12),
  positionTry(0),
  property(0),
  layerBlock(0),
  container(0),
  grouping(0);

  const CssRuleKind(this.code);

  final int code;
}

/// One rule of a style sheet.
final class JsCssRule extends JsObject {
  JsCssRule(
    super.proto,
    this.sheet,
    this.parent,
    this.kind,
    this.prelude,
    this.body,
  ) : children = null;

  final JsCssSheet sheet;
  final JsCssRule? parent;
  final CssRuleKind kind;

  /// Selector text or at-rule name and condition.
  String prelude;

  /// The text inside the braces of a rule that holds declarations, or the
  /// whole text of a statement rule.
  String body;

  /// The rules inside a grouping rule, `null` for the other kinds.
  List<JsCssRule>? children;

  /// The rule's `styleMap`, made on first read.
  JsStylePropertyMap? styleMap;

  @override
  String get className => 'CSSRule';

  /// The rules nested in a style rule, made on first read.
  List<JsCssRule>? nested;

  /// The text of the declarations of a style rule, its nested rules left
  /// out, or the whole body of any other rule.
  String get declarationText => switch (kind) {
    CssRuleKind.style => RuleText.splitBody(body).$1,
    _ => body,
  };

  /// The rule as script reads it, serialized as Chrome writes it.
  String get cssText {
    final inner = children;
    if (inner != null) {
      if (kind == CssRuleKind.keyframes) {
        final frames = [for (final rule in inner) '  ${rule.cssText}\n'];
        return '$prelude { \n${frames.join()}}';
      }
      final head = switch (kind) {
        CssRuleKind.media => RuleText.media(prelude),
        _ => prelude,
      };
      final rules = [
        for (final rule in inner) '  ${RuleText.indent(rule.cssText)}\n',
      ];
      return '$head {\n${rules.join()}}';
    }
    return switch (kind) {
      CssRuleKind.import => '${RuleText.import(prelude)};',
      CssRuleKind.namespace || CssRuleKind.charset => '$prelude;',
      CssRuleKind.style => _styleText(),
      CssRuleKind.fontFace => _block(prelude, _fontFaceText()),
      CssRuleKind.keyframe => _block(RuleText.keyText(prelude), _checked()),
      CssRuleKind.page ||
      CssRuleKind.property ||
      CssRuleKind.positionTry => _block(
        prelude,
        serializeDeclarations(parseDeclarations(body)),
      ),
      _ => '$prelude { ${body.trim()} }',
    };
  }

  /// The rule as the style engine is given it again after script changed
  /// its sheet: the declarations as written, values the engine may not
  /// know of kept.
  String get sourceText {
    final inner = children;
    if (inner != null) {
      return '$prelude { ${inner.map((rule) => rule.sourceText).join(' ')} }';
    }
    return switch (kind) {
      CssRuleKind.import ||
      CssRuleKind.namespace ||
      CssRuleKind.charset => '$prelude;',
      CssRuleKind.style => _block(
        prelude,
        [
          serializeDeclarations(parseDeclarations(declarationText)),
          nestedText,
        ].where((part) => part.isNotEmpty).join(' '),
      ),
      CssRuleKind.fontFace ||
      CssRuleKind.page ||
      CssRuleKind.property ||
      CssRuleKind.positionTry ||
      CssRuleKind.keyframe => _block(
        prelude,
        serializeDeclarations(parseDeclarations(body)),
      ),
      _ => '$prelude { ${body.trim()} }',
    };
  }

  /// A font face's descriptors with their addresses quoted and their code
  /// points written short, as Chrome writes them.
  String _fontFaceText() => serializeDeclarations([
    for (final (name, value) in parseDeclarations(body))
      switch (name.toLowerCase()) {
        'src' => (name, RuleText.urls(value)),
        'unicode-range' => (name, RuleText.unicodeRange(value)),
        _ => (name, value),
      },
  ]);

  String _checked() => serializeDeclarations(checkedDeclarations());

  String? _checkedFrom;
  List<(String, String)> _checkedList = const [];

  /// The declarations as a browser keeps them: invalid ones dropped, values
  /// in their specified form, a property set twice once.
  List<(String, String)> checkedDeclarations() {
    final text = declarationText;
    if (text != _checkedFrom) {
      _checkedList = JsStyleObject.checkDeclarations(
        sheet.api.ctx,
        parseDeclarations(text),
      );
      _checkedFrom = text;
    }
    return List.of(_checkedList);
  }

  /// The text of the rules nested in a style rule's body.
  String get nestedText => switch (nested) {
    final List<JsCssRule> rules =>
      rules.map((rule) => rule.sourceText).join(' '),
    null => switch (kind) {
      CssRuleKind.style => RuleText.splitBody(body).$2.join(' '),
      _ => '',
    },
  };

  static String _block(String head, String declarations) =>
      switch (declarations) {
        '' => '$head { }',
        final text => '$head { $text }',
      };

  /// The selector as script reads it; a nested rule's relative selector
  /// starts from its parent, `&`.
  String get selectorText {
    final selector = RuleText.selector(prelude);
    final relative =
        parent?.kind == CssRuleKind.style &&
        (selector.startsWith('>') ||
            selector.startsWith('+') ||
            selector.startsWith('~'));
    return switch (relative) {
      true => '& $selector',
      false => selector,
    };
  }

  String _styleText() {
    final selector = selectorText;
    final declarations = _checked();
    final inner = nested ?? sheet.api.nestedRules(this);
    if (inner.isEmpty) return _block(selector, declarations);
    final lines = [
      if (declarations.isNotEmpty)
        for (final declaration in declarations.split('; '))
          switch (declaration.endsWith(';')) {
            true => '  $declaration\n',
            false => '  $declaration;\n',
          },
      for (final rule in inner) '  ${RuleText.indent(rule.cssText)}\n',
    ];
    return '$selector {\n${lines.join()}}';
  }
}

/// A `CSSStyleSheet`, owned by a `<style>` or `<link>` element or made by
/// script.
final class JsCssSheet extends JsObject {
  JsCssSheet(
    super.proto,
    this.api,
    this.ownerNode, {
    this.constructed = false,
  });

  final CssomApi api;
  final int ownerNode;
  final bool constructed;
  var disabled = false;
  var mediaText = '';
  List<JsCssRule>? rules;
  String parsedFrom = '';

  /// Source text of a constructed sheet.
  String text = '';
  var dirty = false;

  @override
  String get className => 'CSSStyleSheet';

  /// Tells the page this sheet's rules changed.
  void mutated() => api.markDirty(this);
}

/// A `CSSRuleList` or `StyleSheetList`: a live, read-only list that reads
/// its items afresh on every access.
final class JsLiveList extends JsObject {
  JsLiveList(super.proto, this.items, this.name) {
    propShape = Shape.exotic;
  }

  final List<Object?> Function() items;
  final String name;

  @override
  String get className => name;

  @override
  Object? lookup(String key) {
    final index = int.tryParse(key);
    if (index != null && '$index' == key) {
      final list = items();
      if (index < 0 || index >= list.length) return missing;
      return list[index];
    }
    return super.lookup(key);
  }

  @override
  bool hasOwn(String key) {
    final index = int.tryParse(key);
    if (index != null && '$index' == key) {
      return index >= 0 && index < items().length;
    }
    return super.hasOwn(key);
  }

  @override
  List<String> ownKeys() => [
    for (var index = 0; index < items().length; index++) '$index',
    ...super.ownKeys(),
  ];
}

/// A declaration block that belongs to a rule.
final class JsRuleStyle extends JsStyleBase {
  JsRuleStyle(super.proto, super.ctx, this.rule);

  final JsCssRule rule;

  @override
  JsObject? get parentRule => rule;

  @override
  List<(String, String)> declarations() => switch (rule.kind) {
    CssRuleKind.style || CssRuleKind.keyframe => rule.checkedDeclarations(),
    _ => parseDeclarations(rule.body),
  };

  @override
  void store(List<(String, String)> declarations) {
    _write(serializeDeclarations(declarations));
  }

  void _write(String declarations) {
    final nested = rule.nestedText;
    rule.body = switch (nested.isEmpty) {
      true => declarations,
      false => '$declarations $nested',
    };
    rule.sheet.mutated();
  }

  @override
  String get text => switch (rule.kind) {
    CssRuleKind.style || CssRuleKind.keyframe => serializeDeclarations(
      declarations(),
    ),
    _ => rule.body.trim(),
  };

  @override
  set text(String value) => _write(value);
}

/// The declarations of an `@position-try` rule, which take only the
/// properties the rule allows.
final class JsPositionTryStyle extends JsRuleStyle {
  JsPositionTryStyle(super.proto, super.ctx, super.rule);

  @override
  String get className => 'CSSPositionTryDescriptors';

  @override
  void store(List<(String, String)> declarations) =>
      super.store(PositionTryDescriptors.keep(declarations));

  @override
  set text(String value) => super.store(
    PositionTryDescriptors.read(parseDeclarations(value)),
  );
}

/// The CSS object model: `document.styleSheets`, `element.sheet`,
/// `CSSStyleSheet`, `insertRule`, `adoptedStyleSheets` and `CSS`.
final class CssomApi {
  CssomApi(this.ctx, this.exceptions, this.styleApi, this.typedOm);

  /// Makes the numbers `CSS.px()` and the like return.
  final TypedOm typedOm;

  late final StylePropertyMaps _styleMaps = StylePropertyMaps(vm, typedOm);

  final DomContext ctx;
  final DomExceptionApi exceptions;
  final StyleApi styleApi;

  late final JsObject sheetProto;
  late final JsObject ruleProto;
  late final JsObject listProto;
  late final JsObject mediaListProto;
  final Map<CssRuleKind, JsObject> _kindProtos = {};
  final Map<int, JsCssSheet> _owned = {};
  final List<JsCssSheet> _dirty = [];
  JsArray? _adopted;
  final Map<int, JsArray> _adoptedByRoot = {};

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  /// Reads stylesheet files for `<link>` elements.
  String? Function(String href)? readSheet;

  // ───────────── sheet text and rules ─────────────

  String _sourceOf(JsCssSheet sheet) {
    if (sheet.constructed) return sheet.text;
    final node = sheet.ownerNode;
    if (arena.tagAtom[node] == Atoms.link) {
      final href = arena.attribute(node, Atoms.hrefAttr);
      if (href == null) return '';
      return readSheet?.call(href) ?? '';
    }
    return arena.textContent(node);
  }

  List<JsCssRule> rulesOf(JsCssSheet sheet) {
    final existing = sheet.rules;
    if (existing != null && (sheet.dirty || sheet.constructed)) return existing;
    final source = _sourceOf(sheet);
    if (existing != null && source == sheet.parsedFrom) return existing;
    sheet.parsedFrom = source;
    return sheet.rules = _parseRules(sheet, null, source);
  }

  List<JsCssRule> _parseRules(
    JsCssSheet sheet,
    JsCssRule? parent,
    String text,
  ) {
    final rules = <JsCssRule>[];
    // @import and @namespace stand only before every other rule; later ones
    // are dropped, as a browser drops them.
    var pastHead = false;
    for (final source in CssText.splitRules(text)) {
      final rule = _makeRule(sheet, parent, source);
      if (rule == null) continue;
      final lower = rule.prelude.toLowerCase();
      final isHead =
          rule.kind == CssRuleKind.import ||
          rule.kind == CssRuleKind.charset ||
          lower.startsWith('@namespace');
      final isLayerList = lower.startsWith('@layer') && rule.children == null;
      if (isHead && pastHead) continue;
      if (!isHead && !isLayerList) pastHead = true;
      rules.add(rule);
    }
    return rules;
  }

  /// The rules nested in the style rule [rule], made on first read.
  List<JsCssRule> nestedRules(JsCssRule rule) {
    if (rule.nested case final made?) return made;
    final texts = RuleText.splitBody(rule.body).$2;
    if (texts.isEmpty) return const [];
    return rule.nested = [
      for (final text in texts) ?_makeRule(rule.sheet, rule, text),
    ];
  }

  /// The rule [text] holds, or `null` when it is not valid: an
  /// `@position-try` rule without a dashed name.
  JsCssRule? _makeRule(
    JsCssSheet sheet,
    JsCssRule? parent,
    String text, {
    bool keyframe = false,
  }) {
    final (prelude, body) = CssText.parts(text);
    final lower = prelude.toLowerCase();
    final CssRuleKind kind;
    if (keyframe) {
      kind = CssRuleKind.keyframe;
    } else if (lower.startsWith('@media')) {
      kind = CssRuleKind.media;
    } else if (lower.startsWith('@import')) {
      kind = CssRuleKind.import;
    } else if (lower.startsWith('@font-face')) {
      kind = CssRuleKind.fontFace;
    } else if (lower.startsWith('@page')) {
      kind = CssRuleKind.page;
    } else if (lower.startsWith('@position-try')) {
      final name = PositionTryDescriptors.nameOf(prelude);
      if (name == null || body == null) return null;
      return JsCssRule(
        _kindProtos[CssRuleKind.positionTry] ?? ruleProto,
        sheet,
        parent,
        CssRuleKind.positionTry,
        '@position-try $name',
        serializeDeclarations(
          PositionTryDescriptors.read(parseDeclarations(body)),
        ),
      );
    } else if (lower.startsWith('@keyframes') ||
        lower.startsWith('@-webkit-keyframes')) {
      kind = CssRuleKind.keyframes;
    } else if (lower.startsWith('@namespace')) {
      kind = CssRuleKind.namespace;
    } else if (lower.startsWith('@charset')) {
      kind = CssRuleKind.charset;
    } else if (lower.startsWith('@supports')) {
      kind = CssRuleKind.supports;
    } else if (lower.startsWith('@layer') && body != null) {
      kind = CssRuleKind.layerBlock;
    } else if (lower.startsWith('@container')) {
      kind = CssRuleKind.container;
    } else if (lower.startsWith('@property') && body != null) {
      kind = CssRuleKind.property;
    } else if (lower.startsWith('@') && body != null) {
      kind = CssRuleKind.grouping;
    } else if (lower.startsWith('@')) {
      kind = CssRuleKind.namespace;
    } else {
      kind = CssRuleKind.style;
    }
    final rule = JsCssRule(
      _kindProtos[kind] ?? ruleProto,
      sheet,
      parent,
      kind,
      prelude,
      body ?? text,
    );
    switch (kind) {
      case CssRuleKind.media ||
          CssRuleKind.supports ||
          CssRuleKind.layerBlock ||
          CssRuleKind.container ||
          CssRuleKind.grouping:
        rule.children = _parseRules(sheet, rule, body ?? '');
      case CssRuleKind.keyframes:
        rule.children = [
          for (final inner in CssText.splitRules(body ?? ''))
            ?_makeRule(sheet, rule, inner, keyframe: true),
        ];
      default:
        break;
    }
    return rule;
  }

  /// Records a change to [sheet] and has it written back soon.
  void markDirty(JsCssSheet sheet) {
    if (sheet.dirty) return;
    sheet.dirty = true;
    _dirty.add(sheet);
    vm.microtasks.add(flush);
    ctx.onStyleSheetsChanged?.call();
  }

  /// Writes the rules of changed sheets back to their style elements.
  void flush() {
    if (_dirty.isEmpty) return;
    final sheets = List.of(_dirty);
    _dirty.clear();
    for (final sheet in sheets) {
      sheet.dirty = false;
      final rules = sheet.rules;
      if (rules == null) continue;
      final text = rules.map((rule) => rule.sourceText).join('\n');
      sheet.parsedFrom = text;
      if (sheet.constructed) {
        sheet.text = text;
        continue;
      }
      final node = sheet.ownerNode;
      if (arena.tagAtom[node] != Atoms.style) continue;
      arena.clearChildren(node);
      if (text.isNotEmpty) arena.appendChild(node, arena.createTextNode(text));
    }
    ctx.onStyleSheetsChanged?.call();
  }

  /// Rules the engine adds itself, such as the keyframes behind
  /// `element.animate`.
  final List<String> internalRules = [];

  /// The style text of every adopted sheet, in order.
  List<String> adoptedStyleText() {
    final list = _adopted;
    final out = <String>[];
    if (internalRules.isNotEmpty) out.add(internalRules.join('\n'));
    if (list == null) return out;
    return out..addAll(_sheetTexts(list));
  }

  List<String> _sheetTexts(JsArray list) {
    final out = <String>[];
    for (final item in list.list) {
      if (item is! JsCssSheet || item.disabled) continue;
      final rules = item.rules;
      out.add(switch (rules) {
        final List<JsCssRule> parsed when item.dirty =>
          parsed.map((rule) => rule.sourceText).join('\n'),
        _ => item.text,
      });
    }
    return out;
  }

  /// The style text adopted into each shadow root, by root node.
  Map<int, List<String>> adoptedScopedText() => {
    for (final entry in _adoptedByRoot.entries)
      entry.key: _sheetTexts(entry.value),
  };

  /// `shadowRoot.adoptedStyleSheets`, on the `ShadowRoot` prototype.
  void installRootAdopted(JsObject proto) {
    vm.accessor(
      proto,
      'adoptedStyleSheets',
      (thisValue, _) {
        return _adoptedByRoot.putIfAbsent(
          ctx.unwrap(thisValue),
          vm.newArray,
        );
      },
      (thisValue, args) {
        final value = argAt(args, 0);
        if (value is! JsArray) {
          vm.throwError(
            'TypeError',
            "Failed to set the 'adoptedStyleSheets' property on 'ShadowRoot': The provided value is not an array.",
          );
        }
        for (final item in value.list) {
          if (item is! JsCssSheet || !item.constructed) {
            vm.throwError(
              'TypeError',
              "Failed to set the 'adoptedStyleSheets' property on 'ShadowRoot': Failed to convert value to 'CSSStyleSheet'.",
            );
          }
        }
        _adoptedByRoot[ctx.unwrap(thisValue)] = value;
        ctx.onStyleSheetsChanged?.call();
        return undefined;
      },
    );
  }

  // ───────────── installation ─────────────

  /// Whether script turned off the sheet of [node] through `sheet.disabled`.
  bool sheetDisabled(int node) => _owned[node]?.disabled ?? false;

  JsCssSheet sheetFor(int node) =>
      _owned.putIfAbsent(node, () => JsCssSheet(sheetProto, this, node));

  JsCssSheet _sheetSelf(Object? value) {
    if (value is JsCssSheet) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsCssRule _ruleSelf(Object? value) {
    if (value is JsCssRule) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void install() {
    _styleMaps.install();
    sheetProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    ruleProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    listProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    mediaListProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    _installSheet();
    _installRules();
    _installMediaList();
    _installDocument();
    _installCss();
    vm.accessor(
      ctx.documentProto,
      'adoptedStyleSheets',
      (_, _) {
        return _adopted ??= vm.newArray();
      },
      (_, args) {
        final value = argAt(args, 0);
        if (value is! JsArray) {
          vm.throwError(
            'TypeError',
            "Failed to set the 'adoptedStyleSheets' property on 'Document': The provided value is not an array.",
          );
        }
        for (final item in value.list) {
          if (item is! JsCssSheet || !item.constructed) {
            vm.throwError(
              'TypeError',
              "Failed to set the 'adoptedStyleSheets' property on 'Document': Failed to convert value to 'CSSStyleSheet'.",
            );
          }
        }
        _adopted = value;
        ctx.onStyleSheetsChanged?.call();
        return undefined;
      },
    );
  }

  late final JsObject _ruleListProto = _listProto('CSSRuleList');
  late final JsObject _sheetListProto = _listProto('StyleSheetList');
  final Map<Object, JsLiveList> _ruleLists = Map.identity();

  JsObject _listProto(String name) {
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    JsLiveList self(Object? value) {
      if (value is JsLiveList) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(
      proto,
      'length',
      (thisValue, _) => self(thisValue).items().length,
    );
    vm.method1(proto, 'item', (thisValue, first) {
      final list = self(thisValue).items();
      final index = vm.toInteger(first);
      if (index < 0 || index >= list.length) return null;
      return list[index];
    }, arity: 1);
    final arrayIterator = vm.arrayProto.lookup('@@iterator');
    vm.method(proto, '@@iterator', (thisValue, _) {
      if (arrayIterator is! JsFunction) return undefined;
      return vm.callFunction(
        arrayIterator,
        vm.newArray([...self(thisValue).items()]),
        const [],
      );
    });
    return proto;
  }

  /// The live `cssRules` of [owner], a sheet or a grouping rule.
  JsLiveList _ruleList(Object owner, List<JsCssRule> Function() rules) =>
      _ruleLists[owner] ??= JsLiveList(
        _ruleListProto,
        () => [...rules()],
        'CSSRuleList',
      );

  void _installSheet() {
    final styleSheet = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'StyleSheet',
      styleSheet,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    sheetProto.proto = styleSheet;
    vm.defineConstructor(
      'CSSStyleSheet',
      sheetProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'CSSStyleSheet': Please use the 'new' operator.",
      ),
      (args, target) {
        final sheet = JsCssSheet(
          vm.prototypeFor(target, sheetProto),
          this,
          DocumentArena.noNode,
          constructed: true,
        );
        sheet.rules = [];
        final options = argAt(args, 0);
        if (options is JsObject) {
          sheet.disabled = vm.toBoolean(vm.getProp(options, 'disabled'));
          final media = vm.getProp(options, 'media');
          if (!identical(media, undefined)) {
            sheet.mediaText = vm.toStringValue(media);
          }
        }
        return sheet;
      },
    );
    vm.fillOnFirstUse([styleSheet, sheetProto], () {
      vm.accessor(styleSheet, 'type', (_, _) => 'text/css');
      vm.accessor(styleSheet, 'href', (thisValue, _) {
        final sheet = _sheetSelf(thisValue);
        if (sheet.constructed || arena.tagAtom[sheet.ownerNode] != Atoms.link) {
          return null;
        }
        final href = arena.attribute(sheet.ownerNode, Atoms.hrefAttr);
        if (href == null) return null;
        return UrlParts.resolve(ctx.baseUrl, href);
      });
      vm.accessor(styleSheet, 'ownerNode', (thisValue, _) {
        final sheet = _sheetSelf(thisValue);
        if (sheet.constructed) return null;
        return ctx.wrap(sheet.ownerNode);
      });
      vm.accessor(styleSheet, 'ownerRule', (_, _) => null);
      vm.accessor(styleSheet, 'parentStyleSheet', (_, _) => null);
      vm.accessor(styleSheet, 'title', (thisValue, _) {
        final sheet = _sheetSelf(thisValue);
        if (sheet.constructed) return null;
        return arena.attribute(sheet.ownerNode, arena.atoms.intern('title'));
      });
      vm.accessor(styleSheet, 'media', (thisValue, _) {
        final sheet = _sheetSelf(thisValue);
        final text = switch (sheet.constructed) {
          true => sheet.mediaText,
          false =>
            arena.attribute(sheet.ownerNode, arena.atoms.intern('media')) ?? '',
        };
        return _mediaList(text);
      });
      vm.accessor(
        styleSheet,
        'disabled',
        (thisValue, _) => _sheetSelf(thisValue).disabled,
        (thisValue, args) {
          final sheet = _sheetSelf(thisValue);
          // The sheet alone is off: Chrome writes no attribute for it.
          sheet.disabled = vm.toBoolean(argAt(args, 0));
          ctx.onStyleSheetsChanged?.call();
          return undefined;
        },
      );
      for (final name in const ['cssRules', 'rules']) {
        vm.accessor(sheetProto, name, (thisValue, _) {
          final sheet = _sheetSelf(thisValue);
          return _ruleList(sheet, () => rulesOf(sheet));
        });
      }
      vm.method(sheetProto, 'insertRule', (thisValue, args) {
        final sheet = _sheetSelf(thisValue);
        final rules = rulesOf(sheet);
        final text = vm.toStringValue(argAt(args, 0));
        final index = switch (argAt(args, 1)) {
          final value when identical(value, undefined) => 0,
          final value => vm.toNumber(value).toInt(),
        };
        return _insert(sheet, null, rules, text, index);
      }, arity: 1);
      vm.method(sheetProto, 'deleteRule', (thisValue, args) {
        final sheet = _sheetSelf(thisValue);
        _delete(sheet, rulesOf(sheet), vm.toNumber(argAt(args, 0)).toInt());
        return undefined;
      }, arity: 1);
      vm.method(sheetProto, 'addRule', (thisValue, args) {
        final sheet = _sheetSelf(thisValue);
        final rules = rulesOf(sheet);
        final index = switch (argAt(args, 2)) {
          final value when identical(value, undefined) => rules.length,
          final value => vm.toNumber(value).toInt(),
        };
        _insert(
          sheet,
          null,
          rules,
          '${vm.toStringValue(argAt(args, 0))} { ${vm.toStringValue(argAt(args, 1))} }',
          index,
        );
        return -1;
      }, arity: 2);
      vm.method(sheetProto, 'removeRule', (thisValue, args) {
        final sheet = _sheetSelf(thisValue);
        _delete(sheet, rulesOf(sheet), vm.toNumber(argAt(args, 0)).toInt());
        return undefined;
      });
      vm.method(sheetProto, 'replaceSync', (thisValue, args) {
        final sheet = _sheetSelf(thisValue);
        if (!sheet.constructed) {
          vm.throwError(
            'NotAllowedError',
            "Failed to execute 'replaceSync' on 'CSSStyleSheet': Can't call replaceSync on non-constructed CSSStyleSheets.",
          );
        }
        sheet.text = vm.toStringValue(argAt(args, 0));
        sheet.rules = _constructedRules(sheet);
        sheet.parsedFrom = sheet.text;
        markDirty(sheet);
        return undefined;
      }, arity: 1);
      vm.method(sheetProto, 'replace', (thisValue, args) {
        final promise = vm.newPromise();
        try {
          final sheet = _sheetSelf(thisValue);
          if (!sheet.constructed) {
            vm.throwError(
              'NotAllowedError',
              "Failed to execute 'replace' on 'CSSStyleSheet': Can't call replace on non-constructed CSSStyleSheets.",
            );
          }
          sheet.text = vm.toStringValue(argAt(args, 0));
          sheet.rules = _constructedRules(sheet);
          sheet.parsedFrom = sheet.text;
          markDirty(sheet);
          vm.resolvePromise(promise, sheet);
        } on JsThrow catch (thrown) {
          vm.rejectPromise(promise, thrown.value);
        }
        return promise;
      }, arity: 1);
      sheetProto.put('@@toStringTag', 'CSSStyleSheet');
    });
  }

  /// The rules of a constructed [sheet]'s text: Chrome drops its @import
  /// rules, which such a sheet cannot load.
  List<JsCssRule> _constructedRules(JsCssSheet sheet) => [
    for (final rule in _parseRules(sheet, null, sheet.text))
      if (rule.kind != CssRuleKind.import) rule,
  ];

  int _insert(
    JsCssSheet sheet,
    JsCssRule? parent,
    List<JsCssRule> rules,
    String text,
    int index,
  ) {
    if (index < 0 || index > rules.length) {
      throw JsThrow(
        exceptions.make(
          'IndexSizeError',
          "Failed to execute 'insertRule' on 'CSSStyleSheet': The index provided ($index) is larger than the maximum index (${rules.length}).",
        ),
      );
    }
    final parsed = CssText.splitRules(text);
    if (parsed.length != 1) {
      throw JsThrow(
        exceptions.make(
          'SyntaxError',
          "Failed to execute 'insertRule' on 'CSSStyleSheet': Failed to parse the rule '$text'.",
        ),
      );
    }
    final rule = _makeRule(
      sheet,
      parent,
      parsed.single,
      keyframe: parent?.kind == CssRuleKind.keyframes,
    );
    if (rule == null) {
      throw JsThrow(
        exceptions.make(
          'SyntaxError',
          "Failed to execute 'insertRule' on 'CSSStyleSheet': Failed to parse the rule '$text'.",
        ),
      );
    }
    if (rule.kind == CssRuleKind.import && sheet.constructed) {
      throw JsThrow(
        exceptions.make(
          'SyntaxError',
          "Failed to execute 'insertRule' on 'CSSStyleSheet': Can't insert @import rules into a constructed stylesheet.",
        ),
      );
    }
    rules.insert(index, rule);
    sheet.rules = switch (parent) {
      null => rules,
      _ => sheet.rules,
    };
    sheet.mutated();
    return index;
  }

  void _delete(JsCssSheet sheet, List<JsCssRule> rules, int index) {
    if (index < 0 || index >= rules.length) {
      throw JsThrow(
        exceptions.make(
          'IndexSizeError',
          "Failed to execute 'deleteRule' on 'CSSStyleSheet': The index provided ($index) is larger than the maximum index (${rules.length - 1}).",
        ),
      );
    }
    rules.removeAt(index);
    sheet.mutated();
  }

  // ───────────── rules ─────────────

  JsObject _mediaList(String text) {
    final list = JsObject(mediaListProto);
    list.put('\u0000text', text);
    list.nonEnumerable = {'\u0000text'};
    return list;
  }

  void _installMediaList() {
    vm.defineConstructor(
      'MediaList',
      mediaListProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([mediaListProto], () {
      List<String> items(Object? thisValue) {
        final text = switch (thisValue) {
          final JsObject object => object.lookup('\u0000text'),
          _ => '',
        };
        if (text is! String || text.trim().isEmpty) return const [];
        return text.split(',').map((part) => part.trim()).toList();
      }

      vm.accessor(
        mediaListProto,
        'mediaText',
        (thisValue, _) => items(thisValue).join(', '),
        (thisValue, args) {
          if (thisValue is JsObject) {
            thisValue.put('\u0000text', vm.toStringValue(argAt(args, 0)));
          }
          return undefined;
        },
      );
      vm.accessor(
        mediaListProto,
        'length',
        (thisValue, _) => items(thisValue).length,
      );
      vm.method(mediaListProto, 'item', (thisValue, args) {
        final list = items(thisValue);
        final index = vm.toNumber(argAt(args, 0)).toInt();
        if (index < 0 || index >= list.length) return null;
        return list[index];
      }, arity: 1);
      vm.method(mediaListProto, 'appendMedium', (thisValue, args) {
        final list = items(thisValue);
        final medium = vm.toStringValue(argAt(args, 0));
        if (!list.contains(medium) && thisValue is JsObject) {
          thisValue.put('\u0000text', [...list, medium].join(', '));
        }
        return undefined;
      }, arity: 1);
      vm.method(mediaListProto, 'deleteMedium', (thisValue, args) {
        final medium = vm.toStringValue(argAt(args, 0));
        if (thisValue is JsObject) {
          thisValue.put(
            '\u0000text',
            items(thisValue).where((item) => item != medium).join(', '),
          );
        }
        return undefined;
      }, arity: 1);
      vm.method(
        mediaListProto,
        'toString',
        (thisValue, _) => items(thisValue).join(', '),
      );
    });
  }

  void _installRules() {
    void kindProto(String name, CssRuleKind kind, {JsObject? parent}) {
      final proto = JsObject(parent ?? ruleProto)..hidesFromEnumeration = true;
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
      _kindProtos[kind] = proto;
    }

    final rule = vm.defineConstructor(
      'CSSRule',
      ruleProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    const constants = {
      'STYLE_RULE': 1,
      'CHARSET_RULE': 2,
      'IMPORT_RULE': 3,
      'MEDIA_RULE': 4,
      'FONT_FACE_RULE': 5,
      'PAGE_RULE': 6,
      'KEYFRAMES_RULE': 7,
      'KEYFRAME_RULE': 8,
      'NAMESPACE_RULE': 10,
      'SUPPORTS_RULE': 12,
    };
    constants.forEach((name, value) {
      rule.put(name, value);
      ruleProto.put(name, value);
    });
    kindProto('CSSStyleRule', CssRuleKind.style);
    final grouping = JsObject(ruleProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'CSSGroupingRule',
      grouping,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    final condition = JsObject(grouping)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'CSSConditionRule',
      condition,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    kindProto('CSSMediaRule', CssRuleKind.media, parent: condition);
    kindProto('CSSSupportsRule', CssRuleKind.supports, parent: condition);
    kindProto('CSSContainerRule', CssRuleKind.container, parent: condition);
    kindProto('CSSLayerBlockRule', CssRuleKind.layerBlock, parent: grouping);
    _kindProtos[CssRuleKind.grouping] = grouping;
    kindProto('CSSImportRule', CssRuleKind.import);
    kindProto('CSSFontFaceRule', CssRuleKind.fontFace);
    kindProto('CSSPageRule', CssRuleKind.page);
    kindProto('CSSPositionTryRule', CssRuleKind.positionTry);
    kindProto('CSSPropertyRule', CssRuleKind.property);
    kindProto('CSSKeyframesRule', CssRuleKind.keyframes);
    kindProto('CSSKeyframeRule', CssRuleKind.keyframe);
    kindProto('CSSNamespaceRule', CssRuleKind.namespace);
    final descriptors = JsObject(styleApi.styleProto)
      ..hidesFromEnumeration = true;
    vm.defineConstructor(
      'CSSPositionTryDescriptors',
      descriptors,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse(
      [ruleProto, grouping, condition, descriptors, ..._kindProtos.values],
      () {
        vm.accessor(
          ruleProto,
          'type',
          (thisValue, _) => _ruleSelf(thisValue).kind.code,
        );
        vm.accessor(
          ruleProto,
          'cssText',
          (thisValue, _) => _ruleSelf(thisValue).cssText,
          (_, _) => undefined,
        );
        vm.accessor(
          ruleProto,
          'parentStyleSheet',
          (thisValue, _) => _ruleSelf(thisValue).sheet,
        );
        vm.accessor(
          ruleProto,
          'parentRule',
          (thisValue, _) => _ruleSelf(thisValue).parent,
        );

        final styleRule = _kindProtos[CssRuleKind.style] ?? ruleProto;
        vm.accessor(styleRule, 'cssRules', (thisValue, _) {
          final rule = _ruleSelf(thisValue);
          return _ruleList(rule, () => nestedRules(rule));
        });
        vm.accessor(
          styleRule,
          'selectorText',
          (thisValue, _) => _ruleSelf(thisValue).selectorText,
          (thisValue, args) {
            final rule = _ruleSelf(thisValue);
            rule.prelude = vm.toStringValue(argAt(args, 0)).trim();
            rule.sheet.mutated();
            return undefined;
          },
        );
        for (final kind in const [
          CssRuleKind.style,
          CssRuleKind.fontFace,
          CssRuleKind.page,
          CssRuleKind.keyframe,
        ]) {
          vm.accessor(_kindProtos[kind] ?? ruleProto, 'style', (thisValue, _) {
            final rule = _ruleSelf(thisValue);
            return JsRuleStyle(styleApi.styleProto, ctx, rule);
          });
        }
        vm.accessor(
          _kindProtos[CssRuleKind.style] ?? ruleProto,
          'styleMap',
          (thisValue, _) {
            final rule = _ruleSelf(thisValue);
            return rule.styleMap ??= _styleMaps.mapOf(
              () => JsRuleStyle(styleApi.styleProto, ctx, rule),
            );
          },
        );
        final positionTry = _kindProtos[CssRuleKind.positionTry] ?? ruleProto;
        vm.accessor(positionTry, 'style', (thisValue, _) {
          final rule = _ruleSelf(thisValue);
          return JsPositionTryStyle(descriptors, ctx, rule);
        });
        vm.accessor(positionTry, 'name', (thisValue, _) {
          final prelude = _ruleSelf(thisValue).prelude;
          return prelude.replaceFirst('@position-try ', '');
        });
        vm.accessor(
          _kindProtos[CssRuleKind.keyframe] ?? ruleProto,
          'keyText',
          (thisValue, _) => RuleText.keyText(_ruleSelf(thisValue).prelude),
          (thisValue, args) {
            final rule = _ruleSelf(thisValue);
            rule.prelude = vm.toStringValue(argAt(args, 0)).trim();
            rule.sheet.mutated();
            return undefined;
          },
        );
        vm.accessor(_kindProtos[CssRuleKind.keyframes] ?? ruleProto, 'name', (
          thisValue,
          _,
        ) {
          final prelude = _ruleSelf(thisValue).prelude;
          return prelude
              .replaceFirst(
                RegExp(r'^@(-webkit-)?keyframes\s*', caseSensitive: false),
                '',
              )
              .trim();
        });
        for (final kind in const [
          CssRuleKind.media,
          CssRuleKind.supports,
          CssRuleKind.container,
        ]) {
          vm.accessor(_kindProtos[kind] ?? ruleProto, 'conditionText', (
            thisValue,
            _,
          ) {
            final prelude = _ruleSelf(thisValue).prelude;
            return prelude.replaceFirst(RegExp(r'^@[\w-]+\s*'), '').trim();
          });
        }
        vm.accessor(_kindProtos[CssRuleKind.media] ?? ruleProto, 'media', (
          thisValue,
          _,
        ) {
          final prelude = _ruleSelf(thisValue).prelude;
          return _mediaList(
            prelude
                .replaceFirst(RegExp(r'^@media\s*', caseSensitive: false), '')
                .trim(),
          );
        });
        final importRule = _kindProtos[CssRuleKind.import] ?? ruleProto;
        vm.accessor(importRule, 'href', (thisValue, _) {
          final prelude = _ruleSelf(thisValue).prelude;
          final match = RegExp(
            'url\\(\\s*["\']?([^"\')]+)["\']?\\s*\\)|["\']([^"\']+)["\']',
          ).firstMatch(prelude);
          return match?.group(1) ?? match?.group(2) ?? '';
        });
        vm.accessor(importRule, 'styleSheet', (_, _) => null);
        vm.accessor(importRule, 'media', (thisValue, _) => _mediaList(''));
        for (final proto in [
          grouping,
          condition,
          _kindProtos[CssRuleKind.keyframes] ?? ruleProto,
        ]) {
          vm.accessor(proto, 'cssRules', (thisValue, _) {
            final rule = _ruleSelf(thisValue);
            return _ruleList(rule, () => rule.children ?? const []);
          });
        }
        for (final proto in [grouping, condition]) {
          vm.method(proto, 'insertRule', (thisValue, args) {
            final rule = _ruleSelf(thisValue);
            final children = rule.children ?? (rule.children = []);
            final index = switch (argAt(args, 1)) {
              final value when identical(value, undefined) => 0,
              final value => vm.toNumber(value).toInt(),
            };
            return _insert(
              rule.sheet,
              rule,
              children,
              vm.toStringValue(argAt(args, 0)),
              index,
            );
          }, arity: 1);
          vm.method(proto, 'deleteRule', (thisValue, args) {
            final rule = _ruleSelf(thisValue);
            _delete(
              rule.sheet,
              rule.children ?? [],
              vm.toNumber(argAt(args, 0)).toInt(),
            );
            return undefined;
          }, arity: 1);
        }
        final keyframes = _kindProtos[CssRuleKind.keyframes] ?? ruleProto;
        vm.method(keyframes, 'appendRule', (thisValue, args) {
          final rule = _ruleSelf(thisValue);
          final children = rule.children ?? (rule.children = []);
          _insert(
            rule.sheet,
            rule,
            children,
            vm.toStringValue(argAt(args, 0)),
            children.length,
          );
          return undefined;
        }, arity: 1);
        vm.method(keyframes, 'deleteRule', (thisValue, args) {
          final rule = _ruleSelf(thisValue);
          final selector = vm.toStringValue(argAt(args, 0)).trim();
          final children = rule.children ?? [];
          final at = children.indexWhere((item) => item.prelude == selector);
          if (at >= 0) _delete(rule.sheet, children, at);
          return undefined;
        }, arity: 1);
        vm.method(keyframes, 'findRule', (thisValue, args) {
          final selector = vm.toStringValue(argAt(args, 0)).trim();
          for (final item
              in _ruleSelf(thisValue).children ?? const <JsCssRule>[]) {
            if (item.prelude == selector) return item;
          }
          return null;
        }, arity: 1);
      },
    );
  }

  // ───────────── document.styleSheets and element.sheet ─────────────

  bool _isSheetElement(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.style) return true;
    if (tag != Atoms.link) return false;
    final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
    return rel.split(RegExp(r'\s+')).contains('stylesheet');
  }

  void _installDocument() {
    vm.defineConstructor(
      'StyleSheetList',
      listProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    late final sheetList = JsLiveList(
      _sheetListProto,
      () => [
        for (final node in ctx.elementsUnder(0))
          if (_isSheetElement(node)) sheetFor(node),
      ],
      'StyleSheetList',
    );
    vm.accessor(ctx.documentProto, 'styleSheets', (_, _) => sheetList);
    for (final tag in [Atoms.style, Atoms.link]) {
      final proto = ctx.tagProtos[tag];
      if (proto == null) continue;
      vm.accessor(proto, 'sheet', (thisValue, _) {
        final node = ctx.unwrap(thisValue);
        if (node == DocumentArena.noNode ||
            !_isSheetElement(node) ||
            !ctx.isConnected(node)) {
          return null;
        }
        return sheetFor(node);
      });
      vm.accessor(
        proto,
        'disabled',
        (thisValue, _) {
          final node = ctx.unwrap(thisValue);
          return arena.hasAttribute(node, arena.atoms.intern('disabled'));
        },
        (thisValue, args) {
          final node = ctx.unwrap(thisValue);
          final atom = arena.atoms.intern('disabled');
          if (vm.toBoolean(argAt(args, 0))) {
            arena.setAttribute(node, atom, '');
          } else {
            arena.removeAttribute(node, atom);
          }
          ctx.onStyleSheetsChanged?.call();
          return undefined;
        },
      );
    }
  }

  // ───────────── CSS, MediaQueryList helpers, fonts ─────────────

  /// Whether [value] holds a `;` or a brace outside brackets and strings.
  static bool _endsDeclaration(String value) {
    var depth = 0;
    String? quote;
    for (var index = 0; index < value.length; index++) {
      final char = value[index];
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(' || '[':
          depth++;
        case ')' || ']':
          depth--;
          if (depth < 0) return true;
        case ';' || '{' || '}' when depth <= 0:
          return true;
      }
    }
    return false;
  }

  /// How many parentheses [text] opens that it does not close, leaving out
  /// the ones a string holds.
  static int _unclosed(String text) {
    var depth = 0;
    int? quote;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x5C) {
        index++;
        continue;
      }
      if (quote != null) {
        if (unit == quote) quote = null;
        continue;
      }
      switch (unit) {
        case 0x22 || 0x27:
          quote = unit;
        case 0x28:
          depth++;
        case 0x29:
          depth--;
      }
    }
    return switch (depth < 0) {
      true => 0,
      false => depth,
    };
  }

  void _installCss() {
    final css = vm.newObject();
    vm.globalObject.put('CSS', css);
    vm.globalObject.nonEnumerable = {...?vm.globalObject.nonEnumerable, 'CSS'};
    vm.fillOnFirstUse([css], () {
      final parser = DeclarationParser(arena.atoms);
      bool supports(String property, String value) {
        final name = property.trim().toLowerCase();
        // A value that is more than one value, as `!important` or a block
        // makes it, is not a value to support. A bracket left open is closed
        // at the end of the text; one closed twice is not.
        final trimmed = value.trim();
        final lower = trimmed.toLowerCase();
        final extra =
            _endsDeclaration(trimmed) ||
            lower.contains(RegExp(r'!\s*important'));
        if (extra) return false;
        if (name.startsWith('--')) return true;
        final deferred = const ['var(', 'env(', 'attr(', 'if('].any(
          lower.contains,
        );
        // A substitution is only known at computed-value time, so only the
        // property can be checked.
        if (deferred) return parser.expand(name, 'inherit') != null;
        final open = _unclosed(trimmed);
        return parser.expand(name, trimmed + ')' * open) != null;
      }

      bool condition(String text) {
        var source = text.trim();
        if (source.startsWith('selector(')) {
          final inner = source.substring(9, source.length - 1);
          return inner.trim().isNotEmpty;
        }
        while (source.startsWith('(') && source.endsWith(')')) {
          final inner = source.substring(1, source.length - 1).trim();
          if (inner.startsWith('(') ||
              inner.startsWith('not') ||
              inner.contains(') and (') ||
              inner.contains(') or (')) {
            source = inner;
            continue;
          }
          break;
        }
        if (source.startsWith('not ')) return !condition(source.substring(4));
        final orParts = source.split(RegExp(r'\)\s+or\s+\('));
        if (orParts.length > 1) {
          return orParts.any(
            (part) => condition('(${part.replaceAll(RegExp(r'^\(|\)$'), '')})'),
          );
        }
        final andParts = source.split(RegExp(r'\)\s+and\s+\('));
        if (andParts.length > 1) {
          return andParts.every(
            (part) => condition('(${part.replaceAll(RegExp(r'^\(|\)$'), '')})'),
          );
        }
        final inner = source.replaceAll(RegExp(r'^\(|\)$'), '');
        final colon = inner.indexOf(':');
        if (colon < 0) return false;
        return supports(inner.substring(0, colon), inner.substring(colon + 1));
      }

      vm.method(css, 'supports', (_, args) {
        if (args.length >= 2) {
          return supports(vm.toStringValue(args[0]), vm.toStringValue(args[1]));
        }
        return condition(vm.toStringValue(argAt(args, 0)));
      }, arity: 1);
      vm.method(css, 'escape', (_, args) {
        final text = vm.toStringValue(argAt(args, 0));
        final out = StringBuffer();
        for (var index = 0; index < text.length; index++) {
          final unit = text.codeUnitAt(index);
          final char = text[index];
          if (unit == 0) {
            out.write('�');
          } else if (unit <= 0x1F || unit == 0x7F) {
            out.write('\\${unit.toRadixString(16)} ');
          } else if (index == 0 && unit >= 0x30 && unit <= 0x39) {
            out.write('\\${unit.toRadixString(16)} ');
          } else if (index == 1 &&
              unit >= 0x30 &&
              unit <= 0x39 &&
              text.codeUnitAt(0) == 0x2D) {
            out.write('\\${unit.toRadixString(16)} ');
          } else if (index == 0 && text.length == 1 && unit == 0x2D) {
            out.write('\\-');
          } else if (unit >= 0x80 ||
              unit == 0x2D ||
              unit == 0x5F ||
              unit >= 0x30 && unit <= 0x39 ||
              unit >= 0x41 && unit <= 0x5A ||
              unit >= 0x61 && unit <= 0x7A) {
            out.write(char);
          } else {
            out.write('\\$char');
          }
        }
        return out.toString();
      }, arity: 1);
      vm.method(css, 'registerProperty', (_, _) => undefined, arity: 1);
      for (final unit in TypedOm.units) {
        vm.method(css, unit, (_, args) {
          final value = vm.toNumber(argAt(args, 0)).toDouble();
          return typedOm.make(value, unit);
        }, arity: 1);
      }
      css.put('@@toStringTag', 'CSS');
    });
  }
}
