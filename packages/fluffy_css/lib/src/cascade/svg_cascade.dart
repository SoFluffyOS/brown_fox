part of 'package:fluffy_css/src/cascade/style_engine.dart';

/// How [StyleEngine.svg] styles a picture: every element once, in document
/// order, against one flat index of the user-agent and author rules. A
/// picture is styled whole and never changes, so none of what a page's
/// engine keeps to restyle a part of it, to style elements when they are
/// read or to match rules once per chain is made, and an app that styles
/// only pictures leaves that code out. The values are worked out by the
/// same code as a page's, so the styles are the same.
extension _SvgCascade on StyleEngine {
  /// The user-agent rules that style elements, filed once for the process
  /// by the sheets they come from, with and without the quirks sheet.
  static final Expando<Map<(bool, int), RuleSet>> _userAgentRules = Expando();

  void _prepareSvg() {
    if (_indexStale) _indexSvg();
    while (_scopes.length < arena.length) {
      _scopes.add(null);
    }
  }

  RuleSet _svgUserAgentRules() {
    final cache = switch (_sharesUserAgent) {
      true => _userAgentRules[_shared] ??= {},
      false => _userAgentRules[this] ??= {},
    };
    return cache.putIfAbsent((_quirksMode, _optgroupAtom), () {
      final rules = RuleSet.flat(optgroupTag: _optgroupAtom);
      for (final rule in _userAgent.rules) {
        if (_stylesElements(rule)) rules.add(rule, 0);
      }
      if (_quirksMode) {
        for (final rule in _quirks.rules) {
          if (_stylesElements(rule)) rules.add(rule, 0);
        }
      }
      return rules;
    });
  }

  /// Whether [rule] styles elements rather than one of the generated boxes
  /// a page's engine files apart (see [_IndexBuild.add]).
  static bool _stylesElements(StyleRule rule) =>
      switch (rule.selector.pseudoElement) {
        PseudoElement.before ||
        PseudoElement.after ||
        PseudoElement.marker ||
        PseudoElement.backdrop ||
        PseudoElement.placeholder ||
        PseudoElement.selection ||
        PseudoElement.firstLetter ||
        PseudoElement.firstLine ||
        PseudoElement.sliderTrack ||
        PseudoElement.sliderThumb => false,
        _ => true,
      };

  /// Files the author rules after the user-agent ones, each sheet's in the
  /// order a page's engine gives them (see [StyleEngine._startIndex]).
  void _indexSvg() {
    final index = RuleSet.borrowing(_svgUserAgentRules(), _ownEntry);
    final sheets = _authorSheets;
    final rules = sheets.fold<int>(
      0,
      (sum, scoped) => sum + scoped.sheet.rules.length,
    );
    final free = StyleEngine._maxOrder - _firstAuthorOrder - rules;
    final share = switch (free > 0) {
      true => free ~/ (sheets.length + 2),
      false => 0,
    };
    final room = switch (share < StyleEngine._roomAfterSheet) {
      true => share,
      false => StyleEngine._roomAfterSheet,
    };
    var base = _firstAuthorOrder + room;
    for (final scoped in sheets) {
      scoped.base = base;
      final origin = switch (scoped.scope) {
        0 => 2,
        _ => 1,
      };
      for (final rule in scoped.sheet.rules) {
        if (_stylesElements(rule)) {
          index.add(rule, origin, scoped.scope, base);
        }
      }
      base += scoped.sheet.rules.length + room;
    }
    index.applyEnvironment(_environment);
    _registerProperties();
    _index = index;
    _indexStale = false;
    _indexedSheets = List.of(_authorSheets);
    _indexedQuirks = _quirksMode;
    _epoch++;
    _ownShares.clear();
    _scopeMemo.clear();
    _svgAncestors.clear();
  }

  void _resolveSvg() {
    _prepareSvg();
    if (arena.length == 0) return;
    _svgAncestors.clear();
    _styleSvgTree();
    if (_settleSchemes()) _styleSvgTree();
    _firstPass = false;
    arena.pipelineDirtyMask &= ~DirtyFlags.style;
  }

  void _styleSvgTree() {
    _pass++;
    matcher.beginPass();
    try {
      _styleSvgNode(0, 0, pool.initialId);
    } finally {
      matcher.endPass();
    }
  }

  /// Styles [node] and what it holds, under the ancestor filter at [bloom]
  /// and its parent's style [parentStyleId].
  void _styleSvgNode(int node, int bloom, int parentStyleId) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.document) {
      _styleSvgChildren(node, bloom, pool.initialId);
      return;
    }
    arena.dirtyFlags[node] &= ~StyleEngine._styleBits;
    if (tag == Atoms.text) {
      arena.styleId[node] = parentStyleId;
      return;
    }
    if (tag == Atoms.comment || tag == Atoms.doctype) return;
    _restyles++;
    final styleId = _computeStyle(node, parentStyleId, bloom, PathTrie.none);
    arena.styleId[node] = styleId;
    _styleSvgChildren(node, _extendBloom(bloom, node), styleId);
  }

  void _styleSvgChildren(int node, int bloom, int styleId) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      _styleSvgNode(child, bloom, styleId);
      child = arena.flatNextSibling(child);
    }
  }

  (int, Map<int, String>) _svgInstanceStyle(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
  ) {
    final savedWords = _bloomWords;
    _bloomWords = Int32List.fromList(_svgAncestorWords(_styleParent(node)));
    final ownScope = _customScopeOf(node);
    final styleId = _computeStyle(
      node,
      parentStyleId,
      0,
      PathTrie.none,
      plain: true,
      parentScopeOverride: parentScope,
    );
    final scope = _customScopeOf(node);
    _scopes[node] = ownScope;
    _bloomWords = savedWords;
    _rememberInstance(node, parentStyleId, parentScope, styleId, scope);
    return (styleId, scope);
  }

  /// The ancestor filter the children of [node] are matched under, in the
  /// first of two blocks of [AncestorBloom.words] words.
  Int32List _svgAncestorWords(int node) {
    if (_svgAncestors[node] case final known?) return known;
    final ancestors = <int>[];
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      ancestors.add(cursor);
      cursor = _styleParent(cursor);
    }
    const words = AncestorBloom.words;
    final saved = _bloomWords;
    _bloomWords = Int32List((ancestors.length + 2) * words);
    var bloom = 0;
    for (var index = ancestors.length - 1; index >= 0; index--) {
      final ancestor = ancestors[index];
      if (arena.isElement(ancestor)) bloom = _extendBloom(bloom, ancestor);
    }
    final filter = Int32List(words * 2)..setRange(0, words, _bloomWords, bloom);
    _bloomWords = saved;
    return _svgAncestors[node] = filter;
  }
}
