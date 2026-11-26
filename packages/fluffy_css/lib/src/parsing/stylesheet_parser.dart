import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/container_query.dart';
import 'package:fluffy_css/src/parsing/declaration_parser.dart';
import 'package:fluffy_css/src/parsing/font_display.dart';
import 'package:fluffy_css/src/parsing/media.dart';
import 'package:fluffy_css/src/parsing/stylesheet.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Parses CSS text. Invalid rules and declarations are skipped, as a
/// browser does, so one typo never loses the rest of a sheet.
final class StyleSheetParser {
  /// A parser for HTML pages' sheets.
  StyleSheetParser(this.atoms)
    : _declarations = DeclarationParser(atoms),
      _selectors = SelectorParser(atoms),
      _pageRules = const _PageRules();

  /// A parser for the sheets of SVG documents shown on their own, with
  /// [DeclarationParser.svg]. It skips `@import`, `@keyframes`,
  /// `@position-try`, `@font-face` and `@font-feature-values`, which such a
  /// document does not draw with, so an app that parses only their sheets
  /// leaves that code out.
  StyleSheetParser.svg(this.atoms)
    : _declarations = DeclarationParser.svg(atoms),
      _selectors = SelectorParser(atoms),
      _pageRules = null;

  final AtomTable atoms;

  /// The at-rules only pages read; `null` for [StyleSheetParser.svg].
  final _PageRules? _pageRules;
  final DeclarationParser _declarations;
  final SelectorParser _selectors;

  /// Rules one sheet may hold before the rest of it is left unread.
  int maxRules = PageLimits.cssRulesPerSheet;

  BudgetExceeded? _stopped;
  var _depth = 0;

  late String _text;
  var _index = 0;
  var _order = 0;
  var _rules = <StyleRule>[];
  var _imports = <String>[];
  var _importMedia = <String>[];
  var _fontFaces = <FontFaceRule>[];
  var _propertyRules = <PropertyRule>[];
  var _keyframes = <String, List<Keyframe>>{};
  var _positionTry = <String, List<Declaration>>{};
  var _featureValues = <String, Map<String, List<int>>>{};
  var _hasSibling = false;
  var _hasRelational = false;
  var _contexts = <ComplexSelector>[];
  var _hasBases = <CompoundSelector>[];
  var _siblingBases = <CompoundSelector>[];
  var _relationalSiblings = false;
  var _stateMask = 0;

  /// Layer names in the order they first appeared, across every sheet this
  /// parser reads, so `@layer a, b;` in one file orders layers of another.
  final Map<String, int> _layerIndex = {};
  var _layerPath = '';
  var _layer = 0;
  var _anonymousLayers = 0;

  /// The layers the last sheet named, by path in the order it first named
  /// each, with their ids, and the anonymous layers it made, so a copy of
  /// the sheet for another parser can name them in the same order.
  var _touchedLayers = <String, int>{};
  var _madeAnonymous = <String>[];

  /// What [parse] last recorded of layers: each path the sheet named with
  /// its id, in the order first named, and the names of anonymous layers.
  ({Map<String, int> paths, List<String> anonymous}) get lastLayers =>
      (paths: _touchedLayers, anonymous: _madeAnonymous);

  /// Names the layers a sheet another parser read named, as [lastLayers]
  /// gave them, in the same order. Returns the id each old id has here, and
  /// the record as [lastLayers] would give it for this parser.
  ({
    Map<int, int> ids,
    ({Map<String, int> paths, List<String> anonymous}) layers,
  })
  nameLayers(Map<String, int> paths, List<String> anonymous) {
    final renamed = {
      for (final name in anonymous) name: '*anonymous${_anonymousLayers++}',
    };
    final ids = <int, int>{0: 0};
    final named = <String, int>{};
    for (final MapEntry(key: path, value: id) in paths.entries) {
      final here = switch (renamed.isEmpty) {
        true => path,
        false => [
          for (final part in path.split('.')) renamed[part] ?? part,
        ].join('.'),
      };
      final layer = _layerIndex.putIfAbsent(
        here,
        () => _layerIndex.length + 1,
      );
      ids[id] = layer;
      named[here] = layer;
    }
    return (
      ids: ids,
      layers: (paths: named, anonymous: renamed.values.toList()),
    );
  }

  ScopeRule? _scope;
  var _containers = const <ContainerQuery>[];

  /// Parses [css]; rule order starts at [firstOrder] so several sheets of
  /// one origin keep a global source order.
  StyleSheet parse(String css, {int firstOrder = 0}) {
    _text = css;
    _index = 0;
    _order = firstOrder;
    _rules = [];
    _imports = [];
    _importMedia = [];
    _fontFaces = [];
    _propertyRules = [];
    _keyframes = {};
    _positionTry = {};
    _featureValues = {};
    _hasSibling = false;
    _hasRelational = false;
    _contexts = [];
    _hasBases = [];
    _siblingBases = [];
    _relationalSiblings = false;
    _stateMask = 0;
    _scope = null;
    _containers = const [];
    _touchedLayers = {};
    _madeAnonymous = [];
    _stopped = null;
    _depth = 0;
    _rulesUntil(const [], endOfBlock: false);
    return StyleSheet(
      rules: _rules,
      imports: _imports,
      importMedia: _importMedia,
      hasSiblingCombinators: _hasSibling,
      hasRelational: _hasRelational,
      contexts: _contexts,
      hasBases: _hasBases,
      siblingBases: _siblingBases,
      relationalLooksAtSiblings: _relationalSiblings,
      stateMask: _stateMask,
      fontFaces: _fontFaces,
      propertyRules: _propertyRules,
      keyframes: _keyframes,
      positionTry: _positionTry,
      fontFeatureValues: _featureValues,
      stopped: _stopped,
    );
  }

  /// Parses a `style` attribute value into declarations.
  DeclarationBlock parseInline(String text) =>
      DeclarationBlock(_declarationList(text));

  void _rulesUntil(List<MediaCondition> media, {required bool endOfBlock}) {
    if (_depth >= PageLimits.cssNesting) {
      _stopped ??= const BudgetExceeded(
        'CSS rule nesting',
        PageLimits.cssNesting,
      );
      if (endOfBlock) _skipBlock();
      return;
    }
    _depth++;
    try {
      while (true) {
        _skipTrivia();
        if (_index >= _text.length) return;
        if (_rules.length >= maxRules) {
          _stopped ??= BudgetExceeded('CSS rules', maxRules);
          _index = _text.length;
          return;
        }
        // Every turn takes a character, whatever the rule held.
        final turnStart = _index;
        final char = _text[_index];
        if (char == '}') {
          _index++;
          if (endOfBlock) return;
          continue;
        }
        if (char == '@') {
          _atRule(media);
        } else {
          _qualifiedRule(media);
        }
        if (_index <= turnStart) _index = turnStart + 1;
      }
    } finally {
      _depth--;
    }
  }

  void _atRule(List<MediaCondition> media) {
    final nameStart = _index + 1;
    var cursor = nameStart;
    while (cursor < _text.length && _isNameChar(_text.codeUnitAt(cursor))) {
      cursor++;
    }
    final name = _text.substring(nameStart, cursor).toLowerCase();
    _index = cursor;
    final preludeEnd = _findPreludeEnd();
    final prelude = _text.substring(_index, preludeEnd).trim();
    final terminator = switch (preludeEnd < _text.length) {
      true => _text[preludeEnd],
      false => ';',
    };
    _index = switch (preludeEnd < _text.length) {
      true => preludeEnd + 1,
      false => _text.length,
    };
    if (terminator == ';') {
      if (name == 'import') _pageRules?.recordImport(this, prelude);
      if (name == 'layer') {
        for (final part in prelude.split(',')) {
          final layerName = part.trim();
          if (layerName.isNotEmpty) _layerFor(layerName);
        }
      }
      return;
    }
    switch (name) {
      case 'media':
        _rulesUntil([
          ...media,
          MediaCondition.parse(prelude),
        ], endOfBlock: true);
      case 'supports':
        if (_supports(prelude)) {
          _rulesUntil(media, endOfBlock: true);
        } else {
          _skipBlock();
        }
      case 'layer':
        _layerBlock(prelude, media);
      case 'container':
        final saved = _containers;
        _containers = [...saved, ContainerQuery.parse(prelude)];
        _rulesUntil(media, endOfBlock: true);
        _containers = saved;
      case 'scope':
        _scopeBlock(prelude, media);
      case 'document':
        _rulesUntil(media, endOfBlock: true);
      case 'keyframes' || '-webkit-keyframes':
        final body = _blockBody();
        _pageRules?.recordKeyframes(this, prelude, body);
      case 'property':
        _recordProperty(prelude, _blockBody());
      case 'position-try':
        final body = _blockBody();
        _pageRules?.recordPositionTry(this, prelude, body);
      case 'font-feature-values':
        final body = _blockBody();
        _pageRules?.recordFeatureValues(this, prelude, body);
      case 'font-face':
        final body = _blockBody();
        _pageRules?.recordFontFace(this, body);
      default:
        _skipBlock();
    }
  }

  /// Skips the block the reader stands at the start of, and gives the text
  /// inside its braces.
  String _blockBody() {
    final bodyStart = _index;
    _skipBlock();
    final bodyEnd = switch (_index > bodyStart && _text[_index - 1] == '}') {
      true => _index - 1,
      false => _index,
    };
    return _text.substring(bodyStart, bodyEnd);
  }

  void _recordPositionTry(String prelude, String body) {
    final name = prelude.trim();
    // `!important` is not allowed there, so such declarations drop.
    if (!name.startsWith('--')) return;
    _positionTry[name] = [
      for (final declaration in _declarationList(body))
        if (!declaration.important) declaration,
    ];
  }

  static final RegExp _featureBlock = RegExp(
    r'@([a-z-]+)\s*\{([^}]*)\}',
    caseSensitive: false,
  );

  /// A `@font-feature-values` rule: for each family it names, the numbers
  /// of each name its `@styleset`, `@stylistic`, `@character-variant`,
  /// `@swash`, `@ornaments` and `@annotation` blocks give, kept under
  /// `type:name`.
  void _recordFeatureValues(String prelude, String body) {
    final values = <String, List<int>>{};
    for (final block in _featureBlock.allMatches(body)) {
      final type = (block.group(1) ?? '').toLowerCase();
      for (final part in _splitDeclarations(block.group(2) ?? '')) {
        final colon = part.indexOf(':');
        if (colon < 0) continue;
        final name = part.substring(0, colon).trim();
        final numbers = [
          for (final word
              in part
                  .substring(colon + 1)
                  .trim()
                  .split(
                    RegExp(r'\s+'),
                  ))
            ?int.tryParse(word),
        ];
        if (name.isEmpty || numbers.isEmpty) continue;
        values['$type:$name'] = numbers;
      }
    }
    if (values.isEmpty) return;
    for (final family in prelude.split(',')) {
      final name = family
          .trim()
          .replaceAll('"', '')
          .replaceAll("'", '')
          .toLowerCase();
      if (name.isEmpty) continue;
      (_featureValues[name] ??= {}).addAll(values);
    }
  }

  void _recordKeyframes(String name, String body) {
    final cleaned = name.trim().replaceAll('"', '').replaceAll("'", '');
    if (cleaned.isEmpty) return;
    final frames = <Keyframe>[];
    var cursor = 0;
    while (cursor < body.length) {
      final open = body.indexOf('{', cursor);
      if (open < 0) break;
      var depth = 1;
      var close = open + 1;
      while (close < body.length && depth > 0) {
        if (body[close] == '{') depth++;
        if (body[close] == '}') depth--;
        close++;
      }
      final selectors = body.substring(cursor, open).trim().toLowerCase();
      // A declaration marked important is no part of a keyframe.
      final declarations = [
        for (final declaration in _declarationList(
          body.substring(open + 1, close - 1),
        ))
          if (!declaration.important) declaration,
      ];
      for (final part in selectors.split(',')) {
        final stop = part.trim();
        final offset = switch (stop) {
          'from' => 0.0,
          'to' => 1.0,
          _ when stop.endsWith('%') =>
            (double.tryParse(stop.substring(0, stop.length - 1)) ?? -1) / 100,
          _ => -1.0,
        };
        if (offset < 0 || offset > 1) continue;
        frames.add(Keyframe(offset, declarations));
      }
      cursor = close;
    }
    if (frames.isEmpty) return;
    frames.sort((a, b) => a.offset.compareTo(b.offset));
    _keyframes[cleaned] = frames;
  }

  void _recordProperty(String name, String body) {
    final trimmed = name.trim();
    if (!trimmed.startsWith('--')) return;
    String? initial;
    var inherits = true;
    var syntax = '*';
    for (final part in _splitDeclarations(body)) {
      final colon = part.indexOf(':');
      if (colon < 0) continue;
      final key = part.substring(0, colon).trim().toLowerCase();
      final value = part.substring(colon + 1).trim();
      switch (key) {
        case 'initial-value':
          initial = value;
        case 'inherits':
          inherits = value.toLowerCase() != 'false';
        case 'syntax':
          syntax = value.replaceAll(RegExp('^["\']|["\']\$'), '').trim();
      }
    }
    final value = initial;
    if (value == null) return;
    _propertyRules.add(
      PropertyRule(
        name: trimmed,
        initialValue: value,
        inherits: inherits,
        syntax: syntax,
      ),
    );
  }

  void _recordFontFace(String body) {
    String? family;
    var weight = 400.0;
    double? weightMax;
    var italic = false;
    var unicodeRange = '';
    var display = FontDisplay.auto;
    var sizeAdjust = 1.0;
    final sources = <FontSource>[];
    for (final part in _splitDeclarations(body)) {
      final colon = part.indexOf(':');
      if (colon < 0) continue;
      final name = part.substring(0, colon).trim().toLowerCase();
      final value = part.substring(colon + 1).trim();
      switch (name) {
        case 'font-family':
          family = value.replaceAll('"', '').replaceAll("'", '').trim();
        case 'font-weight':
          final lower = value.toLowerCase();
          final words = lower.split(RegExp(r'\s+'));
          weight = switch (lower) {
            'bold' => 700,
            'normal' => 400,
            _ => double.tryParse(words.first) ?? 400,
          };
          // A variable face names the range of weights it draws.
          weightMax = switch (words.length == 2) {
            true => double.tryParse(words.last),
            false => null,
          };
        case 'unicode-range':
          unicodeRange = value;
        case 'font-display':
          display = FontDisplay.parse(value.replaceAll('!important', ''));
        case 'size-adjust':
          sizeAdjust = _sizeAdjust(value) ?? sizeAdjust;
        case 'font-style':
          italic =
              value.toLowerCase().startsWith('italic') ||
              value.toLowerCase().startsWith('oblique');
        case 'src':
          sources.addAll(FontSource.parseList(value));
      }
    }
    final name = family;
    if (name == null || name.isEmpty || sources.isEmpty) return;
    _fontFaces.add(
      FontFaceRule(
        family: name,
        sources: sources,
        weight: weight,
        weightMax: weightMax,
        italic: italic,
        unicodeRange: unicodeRange,
        display: display,
        sizeAdjust: sizeAdjust,
      ),
    );
  }

  /// A `size-adjust` percentage as a factor, or `null` when it is not a
  /// percentage of zero or more.
  static double? _sizeAdjust(String value) {
    final text = value.trim();
    if (!text.endsWith('%')) return null;
    final percent = double.tryParse(text.substring(0, text.length - 1));
    if (percent == null || percent < 0) return null;
    return percent / 100;
  }

  void _recordImport(String prelude) {
    final match = RegExp(
      r'''^(?:url\(\s*["']?([^"')]+)["']?\s*\)|["']([^"']+)["'])''',
    ).firstMatch(prelude);
    if (match == null) return;
    final url = match.group(1) ?? match.group(2);
    if (url == null) return;
    _imports.add(url);
    _importMedia.add(prelude.substring(match.end).trim());
  }

  void _qualifiedRule(List<MediaCondition> media) {
    final preludeEnd = _findPreludeEnd();
    if (preludeEnd >= _text.length || _text[preludeEnd] == ';') {
      _index = switch (preludeEnd < _text.length) {
        true => preludeEnd + 1,
        false => _text.length,
      };
      return;
    }
    final prelude = _text.substring(_index, preludeEnd);
    _index = preludeEnd + 1;
    final bodyStart = _index;
    _skipBlock();
    final bodyEnd = switch (_index > bodyStart && _text[_index - 1] == '}') {
      true => _index - 1,
      false => _index,
    };
    final scope = _scope;
    final selectors = _selectors.parseList(switch (scope) {
      null => prelude,
      _ => _scopeRelative(prelude),
    });
    if (selectors.isEmpty) return;
    var bodyText = _text.substring(bodyStart, bodyEnd);
    List<(String, String)> nested = const [];
    if (bodyText.contains('{')) {
      final split = _splitNested(bodyText);
      bodyText = split.$1;
      nested = split.$2;
    }
    final block = DeclarationBlock(_declarationList(bodyText));
    for (final selector in selectors) {
      if (selector.usesSiblingCombinator) _hasSibling = true;
      if (selector.usesHas) {
        _hasRelational = true;
        if (selector.hasLooksAtSiblings) _relationalSiblings = true;
      }
      selector.collectContexts(_contexts);
      selector.collectRelationalBases(_hasBases, _siblingBases);
      _stateMask |= selector.stateMask;
      _rules.add(
        StyleRule(
          selector: selector,
          block: block,
          order: _order++,
          media: media,
          layer: _layer,
          scope: scope,
          container: _containers,
        ),
      );
    }
    for (final (nestedPrelude, nestedBody) in nested) {
      _nestedRule(prelude.trim(), nestedPrelude, nestedBody, media);
    }
  }

  // ───────────── nesting ─────────────

  /// Separates the declarations of a rule body from the rules nested in it.
  (String, List<(String, String)>) _splitNested(String body) {
    final declarations = StringBuffer();
    final nested = <(String, String)>[];
    var parens = 0;
    var braces = 0;
    var chunkStart = 0;
    var blockStart = -1;
    String? quote;
    for (var index = 0; index < body.length; index++) {
      final char = body[index];
      // A backslash escapes the character after it, in a string or not.
      if (char == '\\') {
        index++;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '(' || '[':
          parens++;
        case ')' || ']':
          parens--;
        case '{':
          if (braces == 0) {
            // A custom property may hold a `{}` block as its value, which
            // is not a nested rule.
            final head = _stripComments(
              body.substring(chunkStart, index),
            ).trimLeft();
            final isCustomValue = head.startsWith('--') && head.contains(':');
            if (!isCustomValue) blockStart = index;
          }
          braces++;
        case '}':
          braces--;
          if (braces == 0 && blockStart >= 0) {
            final prelude = _stripComments(
              body.substring(chunkStart, blockStart),
            ).trim();
            if (prelude.isNotEmpty) {
              nested.add((prelude, body.substring(blockStart + 1, index)));
            }
            chunkStart = index + 1;
            blockStart = -1;
          }
        case ';':
          if (braces == 0 && parens == 0) {
            declarations
              ..write(body.substring(chunkStart, index))
              ..write(';');
            chunkStart = index + 1;
          }
      }
    }
    if (blockStart < 0 && chunkStart < body.length) {
      declarations.write(body.substring(chunkStart));
    }
    return (declarations.toString(), nested);
  }

  /// Turns a rule nested in [parent] into an ordinary rule: `&` stands for
  /// the parent, and a selector without it is a descendant of the parent.
  void _nestedRule(
    String parent,
    String prelude,
    String body,
    List<MediaCondition> media,
  ) {
    final head = prelude.trim();
    if (head.startsWith('@')) {
      // `@media (x) { ... }` inside a rule restyles the same parent.
      _parseFragment('$head { $parent { $body } }', media);
      return;
    }
    final scope = ':is($parent)';
    final parts = <String>[];
    for (final part in SelectorParser.splitList(head)) {
      final text = part.trim();
      if (text.isEmpty) continue;
      parts.add(switch (text.contains('&')) {
        true => text.replaceAll('&', scope),
        false => '$scope $text',
      });
    }
    if (parts.isEmpty) return;
    _parseFragment('${parts.join(', ')} { $body }', media);
  }

  /// Parses [css] as more rules of the sheet being read.
  void _parseFragment(String css, List<MediaCondition> media) {
    final savedText = _text;
    final savedIndex = _index;
    _text = css;
    _index = 0;
    try {
      _rulesUntil(media, endOfBlock: false);
    } finally {
      _text = savedText;
      _index = savedIndex;
    }
  }

  // ───────────── @scope ─────────────

  /// Reads `(root) to (limit)` and parses the rules inside as scoped. A
  /// prelude without a root scopes nothing, as the rules then apply to the
  /// subtree of the style element, which a sheet cannot see.
  void _scopeBlock(String prelude, List<MediaCondition> media) {
    final saved = _scope;
    _scope = _scopeRule(prelude) ?? saved;
    _rulesUntil(media, endOfBlock: true);
    _scope = saved;
  }

  ScopeRule? _scopeRule(String prelude) {
    final text = prelude.trim();
    if (!text.startsWith('(')) return null;
    final rootEnd = _closingParen(text, 0);
    if (rootEnd < 0) return null;
    final roots = _selectors.parseList(text.substring(1, rootEnd));
    if (roots.isEmpty) return null;
    var limits = const <ComplexSelector>[];
    final rest = text.substring(rootEnd + 1).trim();
    if (rest.toLowerCase().startsWith('to')) {
      final open = rest.indexOf('(');
      final close = _closingParen(rest, open);
      if (open > 0 && close > open) {
        limits = _selectors.parseList(
          _scopeRelative(rest.substring(open + 1, close)),
        );
      }
    }
    return ScopeRule(roots: roots, limits: limits);
  }

  /// The index of the parenthesis closing the one at [open], or `-1`.
  static int _closingParen(String text, int open) {
    var depth = 0;
    for (var index = open; index >= 0 && index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  /// Writes each selector of [list] relative to the scoping root: `&` stands
  /// for the root, and a selector that does not name `:scope` is a descendant
  /// of it. The implied root adds no specificity.
  String _scopeRelative(String list) {
    final parts = <String>[];
    for (final part in SelectorParser.splitList(list)) {
      final text = part.trim();
      if (text.isEmpty) continue;
      parts.add(switch ((text.contains('&'), text.contains(':scope'))) {
        (true, _) => text.replaceAll('&', ':where(:scope)'),
        (_, true) => text,
        _ => ':where(:scope) $text',
      });
    }
    return parts.join(', ');
  }

  // ───────────── layers ─────────────

  int _layerFor(String name) {
    final path = switch (_layerPath.isEmpty) {
      true => name,
      false => '$_layerPath.$name',
    };
    final id = _layerIndex.putIfAbsent(path, () => _layerIndex.length + 1);
    _touchedLayers.putIfAbsent(path, () => id);
    return id;
  }

  void _layerBlock(String prelude, List<MediaCondition> media) {
    final savedLayer = _layer;
    final savedPath = _layerPath;
    final name = switch (prelude.trim().isEmpty) {
      true => '*anonymous${_anonymousLayers++}',
      false => prelude.trim(),
    };
    if (prelude.trim().isEmpty) _madeAnonymous.add(name);
    _layer = _layerFor(name);
    _layerPath = switch (savedPath.isEmpty) {
      true => name,
      false => '$savedPath.$name',
    };
    _rulesUntil(media, endOfBlock: true);
    _layer = savedLayer;
    _layerPath = savedPath;
  }

  // ───────────── @supports and @container ─────────────

  /// Whether the condition of `@supports` holds for this engine.
  bool _supports(String condition) {
    final tokens = _SupportsReader(condition, _declarations);
    return tokens.evaluate();
  }

  List<Declaration> _declarationList(String body) {
    final result = <Declaration>[];
    for (final part in _splitDeclarations(body)) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final name = part.substring(0, colon).trim();
      var value = part.substring(colon + 1).trim();
      var important = false;
      final bang = value.lastIndexOf('!');
      if (bang >= 0 &&
          value.substring(bang + 1).trim().toLowerCase() == 'important') {
        important = true;
        value = value.substring(0, bang).trim();
      }
      if (name.isEmpty) continue;
      if (name.startsWith('--')) {
        // An empty value is valid for a custom property: it substitutes as
        // nothing, which the `--toggle: ;` trick relies on.
        result.add(Declaration.custom(name, value, important: important));
        continue;
      }
      if (value.isEmpty) continue;
      // `var()` and `env()` take their values where the element is styled.
      if (value.contains('var(') || EnvironmentVariables.usedIn(value)) {
        result.add(
          Declaration.deferred(
            name.toLowerCase(),
            value,
            important: important,
            logical: DeclarationParser.isLogical(name),
          ),
        );
        continue;
      }
      final expanded = _declarations.expand(name, value);
      if (expanded == null) continue;
      final logical = DeclarationParser.isLogical(name);
      for (final longhand in expanded) {
        result.add(
          Declaration.longhand(
            longhand.prop,
            longhand.value,
            important: important,
            logical: logical,
          ),
        );
      }
    }
    return result;
  }

  /// Expands a deferred declaration once its `var()` references are
  /// substituted.
  List<LonghandValue>? expandResolved(String name, String value) =>
      _declarations.expand(name, value);

  static List<String> _splitDeclarations(String body) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    String? quote;
    for (var index = 0; index < body.length; index++) {
      final char = body[index];
      // A backslash escapes the character after it, in a string or not.
      if (char == '\\') {
        index++;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '/':
          // A comment may hold semicolons and quotes of its own.
          final opensComment =
              index + 1 < body.length && body.codeUnitAt(index + 1) == 0x2A;
          if (!opensComment) continue;
          final close = body.indexOf('*/', index + 2);
          index = switch (close < 0) {
            true => body.length,
            false => close + 1,
          };
        case '"' || "'":
          quote = char;
        case '(' || '{' || '[':
          depth++;
        case ')' || '}' || ']':
          depth--;
        case ';':
          if (depth != 0) continue;
          parts.add(body.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(body.substring(start));
    return [for (final part in parts) _stripComments(part)];
  }

  static String _stripComments(String text) {
    if (!text.contains('/*')) return text;
    return text.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  }

  int _findPreludeEnd() {
    var depth = 0;
    String? quote;
    for (var index = _index; index < _text.length; index++) {
      final char = _text[index];
      // A backslash escapes the character after it, in a string or not.
      if (char == '\\') {
        index++;
        continue;
      }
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
        case '/':
          if (index + 1 < _text.length && _text[index + 1] == '*') {
            final close = _text.indexOf('*/', index + 2);
            if (close < 0) return _text.length;
            index = close + 1;
          }
        case '{' || ';':
          if (depth <= 0) return index;
      }
    }
    return _text.length;
  }

  void _skipBlock() {
    var depth = 1;
    String? quote;
    while (_index < _text.length) {
      final char = _text[_index];
      _index++;
      if (char == '\\') {
        _index++;
        continue;
      }
      if (quote != null) {
        if (char == quote) quote = null;
        continue;
      }
      switch (char) {
        case '"' || "'":
          quote = char;
        case '/':
          if (_index < _text.length && _text[_index] == '*') {
            final close = _text.indexOf('*/', _index + 1);
            _index = switch (close < 0) {
              true => _text.length,
              false => close + 2,
            };
          }
        case '{':
          depth++;
        case '}':
          depth--;
          if (depth == 0) return;
      }
    }
  }

  void _skipTrivia() {
    while (_index < _text.length) {
      final unit = _text.codeUnitAt(_index);
      if (unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C) {
        _index++;
        continue;
      }
      if (unit == 0x2F &&
          _index + 1 < _text.length &&
          _text[_index + 1] == '*') {
        final close = _text.indexOf('*/', _index + 2);
        _index = switch (close < 0) {
          true => _text.length,
          false => close + 2,
        };
        continue;
      }
      if (unit == 0x3C && _text.startsWith('<!--', _index)) {
        _index += 4;
        continue;
      }
      if (unit == 0x2D && _text.startsWith('-->', _index)) {
        _index += 3;
        continue;
      }
      return;
    }
  }

  static bool _isNameChar(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x2D ||
      unit == 0x5F;
}

/// Evaluates the condition of an `@supports` rule: `(property: value)` tests
/// against the declaration parser, `not`, `and`, `or` and `selector()`.
final class _SupportsReader {
  _SupportsReader(this._text, this._declarations);

  final String _text;
  final DeclarationParser _declarations;
  var _index = 0;

  bool evaluate() {
    final result = _or();
    return result ?? false;
  }

  bool? _or() {
    var left = _and();
    while (_consumeWord('or')) {
      final right = _and();
      left = (left ?? false) || (right ?? false);
    }
    return left;
  }

  bool? _and() {
    var left = _not();
    while (_consumeWord('and')) {
      final right = _not();
      left = (left ?? false) && (right ?? false);
    }
    return left;
  }

  bool? _not() {
    _skipSpace();
    if (_consumeWord('not')) {
      final inner = _not();
      return !(inner ?? false);
    }
    return _primary();
  }

  bool? _primary() {
    _skipSpace();
    if (_index >= _text.length) return null;
    if (_text.startsWith('selector(', _index)) {
      final close = _matching(_index + 8);
      if (close < 0) return false;
      _index = close + 1;
      return true;
    }
    if (_text[_index] != '(') {
      // A function such as `font-tech()` that this engine does not know.
      final open = _text.indexOf('(', _index);
      if (open < 0) {
        _index = _text.length;
        return false;
      }
      final close = _matching(open);
      _index = switch (close < 0) {
        true => _text.length,
        false => close + 1,
      };
      return false;
    }
    final close = _matching(_index);
    if (close < 0) {
      _index = _text.length;
      return false;
    }
    final inner = _text.substring(_index + 1, close).trim();
    _index = close + 1;
    if (RegExp(r'^[a-zA-Z-]+\s*[(]').hasMatch(inner) ||
        inner.startsWith('(') ||
        RegExp(r'^not\b', caseSensitive: false).hasMatch(inner)) {
      return _SupportsReader(inner, _declarations).evaluate();
    }
    final colon = inner.indexOf(':');
    if (colon <= 0) return false;
    final name = inner.substring(0, colon).trim().toLowerCase();
    final value = inner.substring(colon + 1).trim();
    if (name.startsWith('--')) return true;
    if (value.isEmpty) return false;
    return _declarations.supports(name, value);
  }

  int _matching(int open) {
    var depth = 0;
    for (var index = open; index < _text.length; index++) {
      switch (_text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  bool _consumeWord(String word) {
    _skipSpace();
    if (!_text.startsWith(word, _index)) return false;
    final end = _index + word.length;
    if (end < _text.length && RegExp(r'[a-zA-Z0-9_-]').hasMatch(_text[end])) {
      return false;
    }
    _index = end;
    return true;
  }

  void _skipSpace() {
    while (_index < _text.length && _text[_index].trim().isEmpty) {
      _index++;
    }
  }
}

/// What only pages' sheets record: `@import`, `@keyframes`,
/// `@position-try`, `@font-face` and `@font-feature-values`.
/// [StyleSheetParser.svg] has none, so an app that parses only SVG
/// documents' sheets leaves this code out.
final class _PageRules {
  const _PageRules();

  void recordImport(StyleSheetParser parser, String prelude) =>
      parser._recordImport(prelude);

  void recordKeyframes(StyleSheetParser parser, String name, String body) =>
      parser._recordKeyframes(name, body);

  void recordPositionTry(StyleSheetParser parser, String name, String body) =>
      parser._recordPositionTry(name, body);

  void recordFeatureValues(
    StyleSheetParser parser,
    String prelude,
    String body,
  ) => parser._recordFeatureValues(prelude, body);

  void recordFontFace(StyleSheetParser parser, String body) =>
      parser._recordFontFace(body);
}
