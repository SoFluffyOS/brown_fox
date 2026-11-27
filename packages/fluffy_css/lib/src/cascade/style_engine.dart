import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/attribute_bucket_memo.dart';
import 'package:fluffy_css/src/cascade/candidate_filter.dart';
import 'package:fluffy_css/src/cascade/color_schemes.dart';
import 'package:fluffy_css/src/cascade/computed_style.dart';
import 'package:fluffy_css/src/cascade/container_queries.dart';
import 'package:fluffy_css/src/cascade/counter_pass.dart';
import 'package:fluffy_css/src/cascade/counters.dart';
import 'package:fluffy_css/src/cascade/element_signals.dart';
import 'package:fluffy_css/src/cascade/environment_change.dart';
import 'package:fluffy_css/src/cascade/estimate_risk.dart';
import 'package:fluffy_css/src/cascade/first_letter.dart';
import 'package:fluffy_css/src/cascade/font_sizes.dart';
import 'package:fluffy_css/src/cascade/invalidation_sets.dart';
import 'package:fluffy_css/src/cascade/logical_sides.dart';
import 'package:fluffy_css/src/cascade/part_matcher.dart';
import 'package:fluffy_css/src/cascade/path_trie.dart';
import 'package:fluffy_css/src/cascade/presentational_hints.dart';
import 'package:fluffy_css/src/cascade/relation_contexts.dart';
import 'package:fluffy_css/src/cascade/rule_index.dart';
import 'package:fluffy_css/src/cascade/rule_set.dart';
import 'package:fluffy_css/src/cascade/scope_matcher.dart';
import 'package:fluffy_css/src/cascade/scope_memo.dart';
import 'package:fluffy_css/src/cascade/shared_user_agent.dart';
import 'package:fluffy_css/src/cascade/stable_rules.dart';
import 'package:fluffy_css/src/cascade/style_attribute_gate.dart';
import 'package:fluffy_css/src/cascade/style_pool.dart';
import 'package:fluffy_css/src/cascade/style_stats.dart';
import 'package:fluffy_css/src/cascade/switched_subjects.dart';
import 'package:fluffy_css/src/cascade/user_agent_stylesheet.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

part 'svg_cascade.dart';

/// What a restyle owes the children of an element: nothing, a restyle of
/// those that took a value of it with `inherit` ([readers]), a restyle
/// because what they inherit changed ([inherited]), or a restyle of the
/// whole subtree ([all]).
enum _Mode { none, readers, inherited, all }

/// An author sheet and the tree it styles: the document, or a shadow root.
final class _AuthorSheet {
  _AuthorSheet(this.sheet, this.scope, this.base);

  final StyleSheet sheet;
  final int scope;

  /// Where the sheet's rules start in source order among all the page's.
  /// A sheet is parsed with its own rules counted from zero, so one parsed
  /// sheet serves at any place; the index leaves room after each sheet, so
  /// a sheet put between two others later moves neither.
  int base;

  int get end => base + sheet.rules.length;
}

/// The text a `content` value generates, when it needs no element.
final class _ContentText {
  const _ContentText(this.text);

  final String? text;
}

/// The pairs of quote marks a generated box writes and how many quotes are
/// open, as `open-quote` and `close-quote` move through its `content`.
final class _Quotes {
  _Quotes(this.pairs, this.depth);

  /// `quotes: auto` in English: curly double quotes, then single ones.
  static const List<(String, String)> auto = [('“', '”'), ('‘', '’')];

  final List<(String, String)> pairs;
  int depth;

  /// The open mark of the current depth, which then deepens.
  String open() {
    final mark = _pairAt(depth)?.$1 ?? '';
    depth++;
    return mark;
  }

  /// The close mark of the quote last opened, or nothing when none is open.
  String close() {
    if (depth == 0) return '';
    depth--;
    return _pairAt(depth)?.$2 ?? '';
  }

  /// The pair of [level], the last one past them, or `null` for none.
  (String, String)? _pairAt(int level) {
    if (pairs.isEmpty) return null;
    return pairs[math.min(level, pairs.length - 1)];
  }
}

/// What the children of a styled element need to be styled on their own:
/// the ancestor filter at them, in the first [AncestorBloom.words] words of
/// [words] (the rest is room for one more level), and their chain.
final class _Frontier {
  _Frontier(this.words, this.chain, this.epoch, this.pass, this.restyles);

  final Int32List words;
  final int chain;

  /// The [StyleEngine._epoch] the filter and chain were worked out in, and
  /// the style pass they follow.
  final int epoch;
  final int pass;

  /// [StyleEngine._restyles] then: while it is the same, nothing above
  /// was restyled.
  final int restyles;
}

/// A style [StyleEngine.instanceStyle] worked out, while nothing was
/// restyled since.
final class _Instance {
  _Instance(
    this.parentScope,
    this.epoch,
    this.restyles,
    this.styleId,
    this.scope,
  );

  final Map<int, String> parentScope;
  final int epoch;
  final int restyles;
  final int styleId;
  final Map<int, String> scope;
}

final class _SharedStyle {
  _SharedStyle(
    this.parentStyleId,
    this.parentScope,
    this.blockIds,
    this.inlineId,
    this.styleId,
    this.scope, {
    required this.readsParent,
    required this.readsViewport,
  });

  /// Whether the style was computed from a length resolved against the
  /// viewport, which every element sharing it reads too.
  final bool readsViewport;

  final int parentStyleId;
  final Map<int, String> parentScope;

  /// The custom property scope the shared style was computed with.
  final Map<int, String> scope;

  /// Whether a value of the style was taken from the parent with `inherit`
  /// for a property that does not inherit.
  final bool readsParent;
  final List<int> blockIds;

  /// The id of the `style` attribute's block, or `-1`.
  final int inlineId;
  final int styleId;
}

/// Resolves computed styles for every element of a [DocumentArena] and keeps
/// them current: a full pass after a sheet changes, an incremental pass that
/// restyles only dirty subtrees after a script or state change.
final class StyleEngine implements StyleInvalidation {
  /// An engine for an HTML page.
  factory StyleEngine(
    DocumentArena arena, {
    MediaEnvironment environment = const MediaEnvironment(),
    StylePool? pool,
    bool sharedAtoms = false,
  }) {
    final engine = StyleEngine._(
      arena,
      SelectorMatcher(arena),
      SharedUserAgent.instance,
      SheetCache.shared,
      environment: environment,
      pool: pool,
      sharedAtoms: sharedAtoms,
    );
    engine
      .._html = _HtmlParts(engine)
      .._chains = _Chains(arena, engine.matcher);
    return engine;
  }

  /// An engine for an SVG document shown on its own. It styles as the HTML
  /// one does, less what only HTML pages have: generated boxes, first
  /// letters, counters, line clamps, anchor fallbacks, container queries,
  /// shadow parts and [animationOverrides]. Its sheets are read by
  /// [StyleSheetParser.svg] and its user-agent sheet is [svgUserAgentCss],
  /// so the properties only box layout reads are left out. An app that
  /// styles only such documents leaves that code out.
  StyleEngine.svg(
    DocumentArena arena, {
    MediaEnvironment environment = const MediaEnvironment(),
    StylePool? pool,
    bool sharedAtoms = false,
  }) : this._(
         arena,
         SelectorMatcher.svg(arena),
         SharedUserAgent.svg,
         SheetCache.svg,
         environment: environment,
         pool: pool,
         sharedAtoms: sharedAtoms,
       );

  StyleEngine._(
    this.arena,
    this.matcher,
    this._shared,
    this._sheetCache, {
    required MediaEnvironment environment,
    required StylePool? pool,
    required this.sharedAtoms,
  }) : pool = pool ?? StylePool(),
       _environment = environment,
       parser = _shared.parser(arena.atoms) {
    final shared = _shared;
    _sharesUserAgent = shared.fits(arena.atoms);
    if (_sharesUserAgent) {
      _userAgent = shared.userAgent;
      _quirks = shared.quirks;
    } else {
      _userAgent = parser.parse(shared.userAgentText);
      _quirks = parser.parse(
        shared.quirksText,
        firstOrder: _userAgent.rules.length,
      );
    }
    _nextOrder = _userAgent.rules.length + _quirks.rules.length;
    arena.styleInvalidation = this;
    final initial = this.pool[this.pool.initialId];
    for (var prop = 0; prop < Prop.count; prop++) {
      _initialKinds[prop] = initial.kindOf(prop);
      _initialFirst[prop] = initial.numberOf(prop);
      _initialSecond[prop] = initial.pxOf(prop);
    }
  }

  final DocumentArena arena;

  /// The process's user-agent sheets of this kind of document.
  final SharedUserAgent _shared;

  /// The parsed sheets this kind of document shares across the process.
  final SheetCache _sheetCache;

  /// What only HTML pages are styled with; `null` for [StyleEngine.svg].
  _HtmlParts? _html;

  /// What matching by chain keeps; `null` for [StyleEngine.svg].
  _Chains? _chains;

  /// Whether the arena's atom table is shared with other documents, whose
  /// engines then share what they work out of the same sheets.
  final bool sharedAtoms;

  /// The computed styles elements point at. Documents whose arenas share
  /// an atom table may share one, so pages that look alike, as the
  /// messages of a chat do, hold their styles once.
  final StylePool pool;
  final StyleSheetParser parser;
  final SelectorMatcher matcher;
  final StyleStats stats = StyleStats();

  /// Which `style` attributes apply, as the page's policy decides.
  late final StyleAttributeGate styleAttributes = StyleAttributeGate(arena);

  late final StyleSheet _userAgent;
  late final StyleSheet _quirks;

  /// Whether the user-agent sheets are the process's shared ones, so their
  /// index can be too.
  var _sharesUserAgent = false;

  /// The user-agent rules filed, with and without the quirks sheet, by the
  /// atom of `optgroup`: built once for the process and copied into each
  /// index a document builds, in place of filing a few hundred rules again
  /// for each document and each time its sheets change.
  static final Expando<Map<(bool, int), _IndexBuild>> _sharedUserAgentIndex =
      Expando();

  /// This engine's own, for user-agent sheets parsed against its atoms.
  final Map<(bool, int), _IndexBuild> _ownUserAgentIndex = {};

  /// This engine's copies of the shared user-agent entries that change as
  /// they are matched; see [IndexedRule.changesInUse].
  final Map<IndexedRule, IndexedRule> _ownEntries = {};

  _IndexBuild _userAgentIndex() {
    final cache = switch (_sharesUserAgent) {
      true => _sharedUserAgentIndex[_shared] ??= {},
      false => _ownUserAgentIndex,
    };
    return cache.putIfAbsent((_quirksMode, _optgroupAtom), () {
      // It names no sheet of this document, which it would keep alive.
      final build = _emptyBuild(sheets: []);
      for (final rule in _userAgent.rules) {
        build.add(rule, 0);
      }
      if (_quirksMode) {
        for (final rule in _quirks.rules) {
          build.add(rule, 0);
        }
      }
      return build;
    });
  }

  IndexedRule _ownEntry(IndexedRule entry) {
    if (!_sharesUserAgent || !entry.changesInUse) return entry;
    return _ownEntries.putIfAbsent(entry, () => IndexedRule.copyOf(entry));
  }

  _IndexBuild _emptyBuild({List<_AuthorSheet>? sheets}) => _IndexBuild(
    _sheetsVersion,
    sheets ?? List.of(_authorSheets),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
    _newSet(),
  );

  /// A new rule set: one split for matching by chain, or a flat one for an
  /// engine that matches each element on its own.
  RuleSet _newSet() =>
      _chains?.ruleSet(_optgroupAtom) ??
      RuleSet.flat(optgroupTag: _optgroupAtom);

  _IndexBuild _borrowingBuild(_IndexBuild from) => _IndexBuild(
    _sheetsVersion,
    List.of(_authorSheets),
    RuleSet.borrowing(from.index, _ownEntry),
    RuleSet.borrowing(from.beforeIndex, _ownEntry),
    RuleSet.borrowing(from.afterIndex, _ownEntry),
    RuleSet.borrowing(from.beforeContent, _ownEntry),
    RuleSet.borrowing(from.afterContent, _ownEntry),
    RuleSet.borrowing(from.markerIndex, _ownEntry),
    RuleSet.borrowing(from.backdropIndex, _ownEntry),
    RuleSet.borrowing(from.placeholderIndex, _ownEntry),
    RuleSet.borrowing(from.selectionIndex, _ownEntry),
    RuleSet.borrowing(from.firstLetterIndex, _ownEntry),
    RuleSet.borrowing(from.firstLineIndex, _ownEntry),
    RuleSet.borrowing(from.trackIndex, _ownEntry),
    RuleSet.borrowing(from.thumbIndex, _ownEntry),
  );

  /// Whether any author rule uses counters; the walk that tracks them runs
  /// only then.
  var _usesCounters = false;
  late final ScopeMatcher _scopeRules = ScopeMatcher(arena, matcher);
  late final PresentationalHints _hints = switch (sharedAtoms) {
    true =>
      (_sharedPresentational[_shared] ??= Expando())[arena.atoms] ??=
          _newHints(),
    false => _newHints(),
  };

  PresentationalHints _newHints() =>
      _html?.hints(arena.atoms) ?? PresentationalHints.svg(arena.atoms);

  /// The hint tables of engines whose documents share an atom table: each
  /// names the same atoms, which every engine interned again.
  static final Expando<Expando<PresentationalHints>> _sharedPresentational =
      Expando();
  final Map<String, DeclarationBlock> _hintCache = {};
  var _quirksMode = false;
  final Map<int, _ContentText> _contentTexts = {};

  /// How the quotes of a `content` value move the depth, by its atom.
  final Map<int, List<int>> _quoteSteps = {};

  /// Whether rules that read only an element's names, its ancestors' names
  /// and a few of their answers are matched once per distinct chain of such
  /// elements. Off, every element is matched on its own; the two give the
  /// same styles, which tests check. [StyleEngine.svg] matches each element
  /// on its own, which styles a picture faster.
  bool matchByChain = true;

  /// Whether this engine matches by chain now.
  bool get _byChain => matchByChain && _chains != null;

  /// Whether the page is laid out with the old compatibility rules.
  bool get quirksMode => _quirksMode;

  set quirksMode(bool value) {
    if (_quirksMode == value) return;
    _quirksMode = value;
    _indexStale = true;
    _sheetsVersion++;
  }

  final List<_AuthorSheet> _authorSheets = [];

  /// The author sheets the rule index was built from, and whether quirks
  /// rules were in it, so a page that reads its sheets again and finds the
  /// ones it had keeps the index and the styles they gave.
  List<_AuthorSheet> _indexedSheets = const [];
  var _indexedQuirks = false;
  final Set<int> _everStyled = {};
  var _nextOrder = 0;
  var _indexStale = true;

  /// No rules, which every set reads until the first index is built.
  static final RuleSet _noRules = RuleSet.flat();
  static IndexedRule _sameEntry(IndexedRule entry) => entry;
  var _index = RuleSet.borrowing(_noRules, _sameEntry);
  var _beforeIndex = RuleSet.borrowing(_noRules, _sameEntry);
  var _afterIndex = RuleSet.borrowing(_noRules, _sameEntry);

  /// The `::before` and `::after` rules that set `content`: a box exists only
  /// when one of these matches, so most elements never run the full gather.
  var _beforeContent = RuleSet.borrowing(_noRules, _sameEntry);
  var _afterContent = RuleSet.borrowing(_noRules, _sameEntry);

  /// The `::marker` rules, and the box each list item they reach keeps its
  /// marker style on, with the text a `content` rule gives the marker.
  var _markerIndex = RuleSet.borrowing(_noRules, _sameEntry);
  final Map<int, int> _markers = {};
  final Map<int, String?> _markerContents = {};
  late final int _markerAtom = arena.atoms.intern('::marker');

  /// The `::backdrop` rules, and the box each element of the top layer keeps
  /// its backdrop style on.
  var _backdropIndex = RuleSet.borrowing(_noRules, _sameEntry);
  final Map<int, int> _backdrops = {};
  late final int _backdropAtom = arena.atoms.intern('::backdrop');

  /// The `::placeholder` rules, and the box each text field keeps its
  /// placeholder style on.
  var _placeholderIndex = RuleSet.borrowing(_noRules, _sameEntry);
  final Map<int, int> _placeholders = {};
  var _selectionIndex = RuleSet.borrowing(_noRules, _sameEntry);
  var _firstLetterIndex = RuleSet.borrowing(_noRules, _sameEntry);
  var _firstLineIndex = RuleSet.borrowing(_noRules, _sameEntry);

  /// The `::-webkit-slider-runnable-track` and `::-webkit-slider-thumb`
  /// rules, and the boxes each range input keeps their styles on.
  var _trackIndex = RuleSet.borrowing(_noRules, _sameEntry);
  var _thumbIndex = RuleSet.borrowing(_noRules, _sameEntry);
  final Map<int, int> _tracks = {};
  final Map<int, int> _thumbs = {};
  late final int _trackAtom = arena.atoms.intern(
    '::-webkit-slider-runnable-track',
  );
  late final int _thumbAtom = arena.atoms.intern('::-webkit-slider-thumb');

  // Whether the pseudo-element sets hold rules, read for every element
  // styled, kept apart from the sets' lengths, which add up their halves.
  var _hasBeforeAfter = false;

  /// The one tag every `::before` and `::after` rule's subject names, or
  /// -1: the user agent's are `q::before` and `q::after`, and a page that
  /// adds none of its own looks for no generated boxes on other elements.
  var _beforeAfterTag = -1;
  var _hasMarkers = false;
  var _hasPlaceholders = false;
  var _hasSelections = false;
  var _hasFirstLetters = false;
  var _hasFirstLines = false;
  var _hasSliderParts = false;

  /// The tag every one of [entries] names its subject by, or -1.
  static int _soleSubjectTag(List<IndexedRule> entries) {
    if (entries.isEmpty) return -1;
    final tag = entries.first.rule.selector.subject.tag;
    if (tag < 0) return -1;
    for (final entry in entries) {
      if (entry.rule.selector.subject.tag != tag) return -1;
    }
    return tag;
  }

  /// Whether [node] may have a `::before` or `::after` box: one it has
  /// already is synced too, so a sheet taken away takes its boxes.
  bool _mayHaveBeforeAfter(int node) =>
      _hasBeforeAfter &&
      (_beforeAfterTag < 0 ||
          arena.tagAtom[node] == _beforeAfterTag ||
          _hasGeneratedBox(node));

  bool _hasGeneratedBox(int node) =>
      arena.pseudoNodes.isNotEmpty &&
      (arena.pseudoOf(node, before: true) != DocumentArena.noNode ||
          arena.pseudoOf(node, before: false) != DocumentArena.noNode);

  void _notePseudoSets() {
    _hasBeforeAfter = _beforeIndex.length + _afterIndex.length > 0;
    _beforeAfterTag = _soleSubjectTag([
      ..._beforeIndex.everything.entries,
      ..._afterIndex.everything.entries,
    ]);
    _hasMarkers = _markerIndex.length > 0;
    _hasPlaceholders = _placeholderIndex.length > 0;
    _hasSelections = _selectionIndex.length > 0;
    _hasFirstLetters = _firstLetterIndex.length > 0;
    _hasFirstLines = _firstLineIndex.length > 0;
    _hasSliderParts = _trackIndex.length + _thumbIndex.length > 0;
  }

  final Map<int, int> _selections = {};
  late final int _selectionAtom = arena.atoms.intern('::selection');
  late final int _placeholderAtom = arena.atoms.intern('::placeholder');
  late final int _optgroupAtom = arena.atoms.intern('optgroup');
  late final int _openAtom = arena.atoms.intern('open');

  /// Distinct chains kept before the lot is dropped, so a page that makes
  /// endless new classes cannot grow the caches without bound.
  static const int _maxChains = 200000;
  var _ownLow = 0;
  var _ownHigh = 0;

  /// The node whose own-name Bloom words are in [_ownLow] and [_ownHigh], or
  /// none while they are not worked out yet.
  var _ownNode = DocumentArena.noNode;
  var _hasSiblingCombinators = false;
  var _stateMask = 0;
  MediaEnvironment _environment;
  var _rootFontSize = _defaultRootFontSize;

  /// The style of the root element, whose line height `rlh` stands for;
  /// `null` before the root is styled.
  ComputedStyle? _rootStyle;

  /// Whether the element being styled is the root.
  var _stylingRoot = false;

  /// The colour scheme each element is in, for the system colors and
  /// `light-dark()` colors it uses.
  late final ColorSchemes colorSchemes = ColorSchemes(
    arena: arena,
    pool: pool,
    environment: () => _environment,
    hasStyle: hasStyle,
  );

  /// What the page shows under itself where it paints no background: the
  /// canvas of a dark scheme, else `0` for the host's own.
  int get canvasColor => colorSchemes.canvasColor(_rootNode());

  /// Whether the page is shown in a dark scheme: its root is in one.
  bool get isDark => colorSchemes.rootIsDark(_rootNode());

  int _rootNode() {
    if (arena.length == 0) return DocumentArena.noNode;
    var node = arena.firstChildIdx[0];
    while (node != DocumentArena.noNode && arena.tagAtom[node] != Atoms.html) {
      node = arena.nextSiblingIdx[node];
    }
    return node;
  }

  /// Decides again whether the page is dark, from the styles just made.
  /// Returns whether every style needs making again.
  bool _settleSchemes() {
    if (!_environment.darkDefaults) return false;
    if (!colorSchemes.settle(_rootNode())) return false;
    _shareCache.clear();
    return true;
  }

  /// Styles every element again, as after a change that reaches them all.
  void _restyleEverything() {
    _passStyled = 0;
    _visitWithMemo(_Mode.all);
  }

  /// Ancestor filters of the elements on the path being styled, one block of
  /// [AncestorBloom.words] words per depth.
  var _bloomWords = Int32List(AncestorBloom.words * 64);

  final Uint8List _kinds = Uint8List(Prop.count);
  final Float64List _first = Float64List(Prop.count);
  final Float64List _second = Float64List(Prop.count);

  /// The element being styled, as far as it is: what [zeroAdvance] reads
  /// its font from.
  late final ComputedStyle _styling = ComputedStyle(
    _kinds,
    _first,
    _second,
    0,
    0,
  );
  final Uint8List _initialKinds = Uint8List(Prop.count);
  final Float64List _initialFirst = Float64List(Prop.count);
  final Float64List _initialSecond = Float64List(Prop.count);

  /// Counts gathers across every engine: entries of the user-agent index
  /// that several documents read mark the gather that met them last.
  static var _gatherSerial = 0;
  final List<int> _matchKeys = [];
  final List<DeclarationBlock> _matchBlocks = [];
  final List<int> _assignedProps = [];
  final List<CssValue> _assignedValues = [];

  /// Indices into [_assignedProps] of flow-relative declarations, which
  /// land on the sides the element's writing mode and direction give them.
  final List<int> _assignedLogical = [];
  final List<int> _assignedRanks = [];
  final List<Map<int, String>?> _scopes = [];
  final Map<String, DeclarationBlock> _inlineCache = {};

  /// Whether the engine may share the styles it works out with the other
  /// engines that may, over the same atom table and pool, while it has no
  /// sheet of its own and the default environment: the pictures of an app
  /// each style a handful of elements in an engine of their own, alike.
  bool sharesStylesAcrossDocuments = false;

  final Map<int, _SharedStyle> _ownShares = {};

  /// The styles shared across the documents of each pool (see
  /// [sharesStylesAcrossDocuments]).
  static final Expando<Expando<Map<int, _SharedStyle>>> _sharesByPool =
      Expando();

  /// [_sharesByPool] of this kind of document.
  late final Expando<Map<int, _SharedStyle>> _sharesOfKind =
      _sharesByPool[_shared] ??= Expando();

  Map<int, _SharedStyle> get _shareCache => switch (_sharesAcross) {
    true => _sharesOfKind[pool] ??= {},
    false => _ownShares,
  };

  bool get _sharesAcross =>
      sharesStylesAcrossDocuments &&
      sharedAtoms &&
      _sharesUserAgent &&
      _authorSheets.isEmpty &&
      !_quirksMode &&
      _rootFontSize == _defaultRootFontSize &&
      _environment == const MediaEnvironment();

  static const double _defaultRootFontSize = 16;

  /// Shared styles kept at most before the lot is dropped; a miss only
  /// computes the style again.
  static const _maxShared = 4096;
  final ScopeMemo _scopeMemo = ScopeMemo();
  final List<int> _inheritedProps = [
    for (var prop = 0; prop < Prop.count; prop++)
      if (PropertyTable.infos[prop].inherited) prop,
  ];
  static const Map<int, String> _emptyScope = {};

  /// Marks a scope that holds values of custom properties that do not
  /// inherit, so children must drop them.
  static const int _dirtyScope = -1;

  /// Initial values of registered (`@property`) custom properties.
  final Map<int, String> _registered = {};

  /// Registered custom properties that do not inherit.
  final Set<int> _nonInheriting = {};

  /// The syntax of each registered custom property that has one.
  final Map<int, String> _syntaxes = {};

  MediaEnvironment get environment => _environment;

  /// A description of how the rule index is bucketed, for profiling.
  String indexShape() {
    _prepare();
    final volatile = _index.volatile;
    final tags = volatile.byTag.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final classes = volatile.byClass.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    String top(List<MapEntry<int, List<IndexedRule>>> entries) => [
      for (final entry in entries.take(6))
        '${arena.atoms.resolve(entry.key)}:${entry.value.length}',
    ].join(',');
    return 'stable=${_index.stable.length} volatile=${volatile.length} '
        'universal=${volatile.universal.length} byId=${volatile.byId.length} '
        'byClass=${volatile.byClass.length} byTag=${volatile.byTag.length} '
        'byAttribute=${volatile.byAttribute.length} '
        'byState=${volatile.byState.length} '
        'byParent=${!volatile.byParent.isEmpty} '
        'chains=${_chains?.trie.length ?? 0} '
        'topTags=${top(tags)} topClasses=${top(classes)}';
  }

  /// The rules matched for every element on its own rather than once per
  /// chain, and those of the per-chain half filed under no name, for
  /// profiling.
  ({RuleIndex volatile, List<StyleRule> stableUniversal}) profiledRules() {
    _prepare();
    return (
      volatile: _index.volatile,
      stableUniversal: [
        for (final entry in _index.stable.universal) entry.rule,
      ],
    );
  }

  /// How many element rules the sheets in use hold.
  int get ruleCount {
    _prepare();
    return _index.length;
  }

  /// Whether any rule reads `:hover`.
  bool get usesHover {
    _prepare();
    return _stateMask & 1 != 0;
  }

  /// Whether any rule reads `:active`.
  bool get usesActive {
    _prepare();
    return _stateMask & 2 != 0;
  }

  /// Whether any rule reads `:focus`.
  bool get usesFocus {
    _prepare();
    return _stateMask & 4 != 0;
  }

  /// The computed style of [node].
  ComputedStyle styleOf(int node) {
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    return pool[arena.styleId[node]];
  }

  /// The style [base], an element's own, would have with [declarations]
  /// set on it, resolved the way the cascade resolves them against [parent]:
  /// what a keyframe's values come to for that element. Nothing is
  /// restyled; inherited effects of the declarations on other properties
  /// are not followed.
  /// [style] reading in [direction], `Kw.ltr` or `Kw.rtl`: the style of the
  /// lines of a block of `unicode-bidi: plaintext`, whose text gives the
  /// direction its lines read in.
  ComputedStyle withDirection(ComputedStyle style, int direction) {
    if (style.keywordOf(Prop.direction) == direction) return style;
    for (var prop = 0; prop < Prop.count; prop++) {
      _kinds[prop] = style.kindOf(prop);
      _first[prop] = style.numberOf(prop);
      _second[prop] = style.pxOf(prop);
    }
    _first[Prop.direction] = direction * 1.0;
    return pool[pool.intern(_kinds, _first, _second)];
  }

  /// The properties a `::first-line` style sets on the text of its line:
  /// those of fonts, colour, spacing, decorations, shadows and case.
  static const List<int> firstLineProperties = [
    Prop.color,
    Prop.fontSize,
    Prop.fontWeight,
    Prop.fontStyle,
    Prop.fontFamily,
    Prop.fontVariantCaps,
    Prop.fontFeatureSettings,
    Prop.fontVariationSettings,
    Prop.fontOpticalSizing,
    Prop.lineHeight,
    Prop.letterSpacing,
    Prop.wordSpacing,
    Prop.textDecorationLine,
    Prop.textDecorationColor,
    Prop.textDecorationStyle,
    Prop.textDecorationThickness,
    Prop.textUnderlineOffset,
    Prop.textUnderlinePosition,
    Prop.textDecorationSkipInk,
    Prop.textShadow,
    Prop.textTransform,
  ];

  /// The [firstLineProperties] the cascade sets on [node] to a value of its
  /// own, one that does not follow its parent's: not `inherit` or `unset`,
  /// nor a font size in `em` or a percentage, nor `bolder` or `lighter`.
  /// Such a value stays on a `::first-line`, whatever the block's is.
  Set<int> ownFirstLineProps(int node) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    final saved = _bloomWords;
    // Every ancestor test passes: the full match decides.
    _bloomWords = Int32List(AncestorBloom.words * 2)
      ..fillRange(0, AncestorBloom.words * 2, -1);
    try {
      _gather(node, 0, PathTrie.none);
    } finally {
      _bloomWords = saved;
    }
    final parentNode = arena.flatParent(node);
    final parent = switch (arena.isElement(parentNode)) {
      true => pool[arena.styleId[parentNode]],
      false => pool[pool.initialId],
    };
    _collectAssignments(_customScopeOf(node), _inlineBlock(node), null);
    _placeLogical(parent);
    final own = <int>{};
    for (var index = 0; index < _assignedProps.length; index++) {
      final prop = _assignedProps[index];
      if (!firstLineProperties.contains(prop)) continue;
      switch (_isOwnValue(prop, _assignedValues[index])) {
        case true:
          own.add(prop);
        case false:
          own.remove(prop);
      }
    }
    return own;
  }

  static bool _isOwnValue(int prop, CssValue value) => switch (value.kind) {
    ValueKind.inherit ||
    ValueKind.unsetKeyword ||
    ValueKind.revert ||
    ValueKind.revertLayer ||
    ValueKind.currentColor => false,
    ValueKind.keyword => prop != Prop.fontWeight,
    ValueKind.length => value.em == 0 && value.ex == 0 && value.percent == 0,
    _ => true,
  };

  /// [style] on the first line of the block in [block] whose `::first-line`
  /// style is [line]: each of [firstLineProperties] that [style] holds as
  /// [block] does, which it inherits from there, takes [line]'s value, as
  /// the text of the line inherits from the `::first-line` box around it;
  /// those in [own], which an element between sets to a value of its own,
  /// keep it. With [relativeSizes] the elements between are known, and a
  /// font size none of them sets of its own is relative to the block's,
  /// which it follows to the line's: a `<small>` on a line of 20px is
  /// 16.67px. A [line] of a block [around] the one in [block], which the
  /// line's box sits inside, sets only what it holds unlike [around]: what
  /// it holds as [around] does it inherits from there, and leaves.
  ComputedStyle onFirstLine(
    ComputedStyle style,
    ComputedStyle block,
    ComputedStyle line, {
    Set<int> own = const {},
    bool relativeSizes = false,
    ComputedStyle? around,
  }) {
    bool takes(int prop) {
      if (own.contains(prop) || !_sameValue(style, block, prop)) return false;
      return around == null || !_sameValue(line, around, prop);
    }

    var changes = false;
    for (final prop in firstLineProperties) {
      if (takes(prop) && !_sameValue(style, line, prop)) changes = true;
    }
    final scalesSize =
        relativeSizes &&
        !own.contains(Prop.fontSize) &&
        block.fontSize > 0 &&
        line.fontSize != block.fontSize &&
        (around == null || line.fontSize != around.fontSize) &&
        !_sameValue(style, block, Prop.fontSize);
    if (!changes && !scalesSize) return style;
    for (var prop = 0; prop < Prop.count; prop++) {
      _kinds[prop] = style.kindOf(prop);
      _first[prop] = style.numberOf(prop);
      _second[prop] = style.pxOf(prop);
    }
    for (final prop in firstLineProperties) {
      if (!takes(prop)) continue;
      _kinds[prop] = line.kindOf(prop);
      _first[prop] = line.numberOf(prop);
      _second[prop] = line.pxOf(prop);
    }
    if (scalesSize) {
      _second[Prop.fontSize] = style.fontSize * line.fontSize / block.fontSize;
    }
    return pool[pool.intern(_kinds, _first, _second)];
  }

  static bool _sameValue(ComputedStyle one, ComputedStyle other, int prop) =>
      one.kindOf(prop) == other.kindOf(prop) &&
      one.numberOf(prop) == other.numberOf(prop) &&
      one.pxOf(prop) == other.pxOf(prop);

  ComputedStyle styleWith(
    ComputedStyle base,
    ComputedStyle parent,
    Iterable<Declaration> declarations,
  ) {
    for (var prop = 0; prop < Prop.count; prop++) {
      _kinds[prop] = base.kindOf(prop);
      _first[prop] = base.numberOf(prop);
      _second[prop] = base.pxOf(prop);
    }
    final rootFont = _rootFontSize;
    for (final declaration in declarations) {
      final value = declaration.value;
      if (declaration.kind != DeclarationKind.longhand || value == null) {
        continue;
      }
      _assign(declaration.prop, value, parent, base.fontSize, rootFont);
    }
    return pool[pool.intern(_kinds, _first, _second)];
  }

  /// Whether the first pass styles only the top of the document, about
  /// [onDemandBudget] elements in document order, and leaves the rest to
  /// be styled when something reads their style: layout as it reaches
  /// them, script, or idle layout ahead of the view. Off, every element is
  /// styled at once; the two give the same styles. A [StyleEngine.svg]
  /// styles every element at once.
  bool styleOnDemand = true;

  /// Elements the first pass styles before the rest waits for a read.
  int onDemandBudget = 800;

  /// The first node a parse still running added after the first pass:
  /// those wait to be read as the first pass leaves the rest of a page,
  /// once a pass styled its budget.
  var _parsedFrom = 1 << 30;

  /// The parser added nodes from [first] on to a document already styled.
  void parsedFrom(int first) {
    if (first < _parsedFrom) _parsedFrom = first;
  }

  /// Per node, whether it waits unstyled; [_unstyledCount] how many do.
  var _unstyled = Uint8List(0);
  var _unstyledCount = 0;

  /// Whether the pass running is the document's first, the one that may
  /// leave elements unstyled, and how many elements it styled so far.
  var _firstPass = true;
  var _passStyled = 0;

  /// Ancestor filters and chains of styled elements whose children wait.
  /// One holds while [_epoch], which moves on when chains are forgotten,
  /// is what it was worked out in, and no element above it was restyled
  /// since: a restyle follows every change to names and answers there.
  final Map<int, _Frontier> _frontiers = {};
  var _epoch = 0;

  /// Frontiers kept at most: any can be worked out again from the root, so
  /// a long page that is never styled to the end holds a bounded number.
  static const _maxFrontiers = 8192;

  /// Frontiers held now, for tests and profiling.
  int get frontierCount => _frontiers.length;

  void _keepFrontier(int node, _Frontier frontier) {
    if (_frontiers.length >= _maxFrontiers) _frontiers.clear();
    _frontiers[node] = frontier;
  }

  /// The style pass running or last run, and per node the pass that last
  /// restyled it.
  var _pass = 0;
  var _restyledIn = Int32List(0);

  /// Elements restyled by passes so far.
  var _restyles = 0;

  /// Room for the ancestor filter of an element styled on its own.
  final Int32List _demandWords = Int32List(AncestorBloom.words * 2);
  late EstimateRisk _riskReach = EstimateRisk(matcher);

  /// Set while layout runs: an element styled then waits to get its
  /// `::before` and `::after` boxes until [flushHeldBoxes], so the tree
  /// does not grow under layout.
  bool holdNewBoxes = false;
  final List<int> _heldBoxes = [];
  var _visiting = false;

  /// Whether [node] got its style yet; one that waits is styled when read.
  bool hasStyle(int node) => !_isUnstyled(node);

  /// Whether elements the first pass left wait unstyled.
  bool get hasWaiting => _unstyledCount != 0;

  /// Where [styleWaitingSlice] goes on from.
  var _waitingCursor = DocumentArena.noNode;

  /// Styles the elements the first pass left waiting a slice of time at a
  /// time, in document order, as layout reaching them would style them one
  /// by one, at least one a call: the inside of an element styled `display:
  /// none` waits on, as no layout reads it. Returns whether the walk came
  /// to the end of the document; the next call after that starts again.
  bool styleWaitingSlice(Duration budget) {
    if (_unstyledCount == 0) {
      _waitingCursor = DocumentArena.noNode;
      return true;
    }
    final clock = Stopwatch()..start();
    var node = switch (_waitingCursor) {
      final cursor
          when cursor != DocumentArena.noNode &&
              cursor < arena.length &&
              arena.isConnected(cursor) =>
        cursor,
      _ => arena.flatFirstChild(0),
    };
    while (node != DocumentArena.noNode) {
      var inside = true;
      if (arena.isElement(node)) {
        if (_unstyledCount != 0 && _isUnstyled(node)) {
          _html?.styleOnDemand(node);
        }
        inside = !pool[arena.styleId[node]].isDisplayNone;
      }
      node = _nextInWalk(node, inside: inside);
      if (clock.elapsed >= budget) break;
    }
    _waitingCursor = node;
    return node == DocumentArena.noNode;
  }

  /// The node after [node] in document order in the flat tree, past what it
  /// holds unless [inside].
  int _nextInWalk(int node, {required bool inside}) {
    if (inside) {
      final child = arena.flatFirstChild(node);
      if (child != DocumentArena.noNode) return child;
    }
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final sibling = arena.flatNextSibling(cursor);
      if (sibling != DocumentArena.noNode) return sibling;
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  bool _isUnstyled(int node) =>
      node >= 0 && node < _unstyled.length && _unstyled[node] != 0;

  /// Whether [node] waits unstyled and no rule can give it what a layout
  /// estimate reads (`display: none`, a position, a transform, a negative
  /// margin, an animation), so an estimate of a box holding it may count it
  /// from the document alone.
  bool waitsUnstyled(int node) {
    if (_unstyledCount == 0 || !_isUnstyled(node)) return false;
    // Layout asks again on every pass; the answer holds until the tree or
    // an attribute changes.
    final version = arena.structureVersion * 1000003 + arena.attributeVersion;
    if (version != _riskVersion || _riskKnown.length < arena.length) {
      _riskVersion = version;
      _riskKnown = Uint8List(arena.length + 256);
    }
    final known = _riskKnown[node];
    if (known != 0) return known == 1;
    final waits = !_risk.reaches(arena, node);
    _riskKnown[node] = switch (waits) {
      true => 1,
      false => 2,
    };
    return waits;
  }

  /// [waitsUnstyled] answers per node, `0` not known, for [_riskVersion].
  var _riskKnown = Uint8List(0);
  var _riskVersion = -1;

  /// Whether elements named [tag] are blocks unless a rule says otherwise,
  /// for estimates that count blocks of elements still unstyled.
  bool isBlockTag(int tag) => (_blockTags ??= {
    for (final name in _blockTagNames) arena.atoms.intern(name),
  }).contains(tag);

  Set<int>? _blockTags;
  static const _blockTagNames = [
    'div',
    'p',
    'ul',
    'ol',
    'li',
    'dl',
    'dt',
    'dd',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'section',
    'article',
    'header',
    'footer',
    'nav',
    'main',
    'aside',
    'table',
    'tbody',
    'thead',
    'tfoot',
    'tr',
    'caption',
    'form',
    'fieldset',
    'figure',
    'figcaption',
    'blockquote',
    'pre',
    'hr',
    'address',
    'details',
    'summary',
    'menu',
    'legend',
    'center',
    'body',
    'html',
  ];

  /// The parent [node] takes its style from: a generated box its element.
  int _styleParent(int node) => switch (arena.isPseudo(node)) {
    true => arena.parentIdx[node],
    false => arena.flatParent(node),
  };

  /// The style of the block the element being styled stands in, [parent]
  /// its parent's: past the inline boxes, and the boxes that make none, it
  /// is in, as a float's containing block is. Its ancestors are styled
  /// before it, so their styles are read from the pool as they are.
  ComputedStyle _blockAround(ComputedStyle parent) {
    var style = parent;
    var cursor = _styleParent(_styledNode);
    while (style.display == Kw.inline || style.display == Kw.contents) {
      if (cursor == DocumentArena.noNode) return style;
      cursor = _styleParent(cursor);
      if (cursor == DocumentArena.noNode || !arena.isElement(cursor)) {
        return style;
      }
      style = pool[arena.styleId[cursor]];
    }
    return style;
  }

  /// Time spent styling elements as something read their style, in
  /// microseconds, since the engine was made: the cascade that layout,
  /// script or idle time ran as they reached elements the first pass left.
  int onDemandMicros = 0;

  final Stopwatch _demandClock = Stopwatch();
  var _demandDepth = 0;

  /// Styles [node] and the ancestors that wait with it, top down.
  void _styleOnDemand(int node) {
    final outermost = _demandDepth == 0;
    if (outermost) {
      _demandClock
        ..reset()
        ..start();
    }
    _demandDepth++;
    try {
      _styleWaiting(node);
    } finally {
      _demandDepth--;
      if (outermost) onDemandMicros += _demandClock.elapsedMicroseconds;
    }
  }

  void _styleWaiting(int node) {
    _prepare();
    final path = <int>[];
    var cursor = node;
    while (_isUnstyled(cursor)) {
      path.add(cursor);
      cursor = _styleParent(cursor);
    }
    if (cursor == DocumentArena.noNode) {
      // Out of the tree: nothing reads it until it is put back.
      for (final waiting in path) {
        _unmark(waiting);
      }
      return;
    }
    final saved = _bloomWords;
    try {
      for (var index = path.length - 1; index >= 0; index--) {
        // Styling an element settles the boxes generated for it too.
        if (_isUnstyled(path[index])) _styleOne(path[index]);
      }
    } finally {
      _bloomWords = saved;
    }
    if (_unstyledCount == 0) _frontiers.clear();
  }

  void _unmark(int node) {
    if (_unstyled[node] == 0) return;
    _unstyled[node] = 0;
    _unstyledCount--;
  }

  /// Styles [node], whose parent is styled, as a pass reaching it would.
  void _styleOne(int node) {
    _unmark(node);
    // A generated box is styled with its element, which came first.
    if (arena.isPseudo(node)) return;
    final parent = _styleParent(node);
    final tag = arena.tagAtom[node];
    final parentStyleId = switch (arena.isElement(parent)) {
      true => arena.styleId[parent],
      false => pool.initialId,
    };
    arena.dirtyFlags[node] &= ~_styleBits;
    if (tag == Atoms.text) {
      arena.styleId[node] = parentStyleId;
      return;
    }
    if (!arena.isElement(node)) return;
    const words = AncestorBloom.words;
    final frontier = _frontierOf(parent);
    _bloomWords = _demandWords..setRange(0, words, frontier.words);
    final chain = _childChain(frontier.chain, node, 0);
    final oldId = arena.styleId[node];
    final styleId = _compute(node, parentStyleId, 0, chain);
    arena.styleId[node] = styleId;
    // An element styled before a pass left it for later may have been laid
    // out with its old style: a change is flagged as a pass flags it.
    if (oldId != pool.initialId) _flagChange(node, oldId, styleId);
    if (onStyleChanged != null) {
      _everStyled.add(node);
      onStyleChanged?.call(node, oldId, styleId, true);
    }
    // Under layout a box made ahead is filled in place; one that was not
    // waits for [flushHeldBoxes].
    _html?.syncBoxes(
      node,
      styleId,
      0,
      chain,
      mayCreate: !holdNewBoxes && !_visiting,
    );
    _html?.noteCounts(node, styleId);
    _html?.contextChanged(node, _bloomWords, 0);
    if (_hasElementChild(node)) {
      final childBloom = _extendBloom(0, node);
      _keepFrontier(
        node,
        _Frontier(
          Int32List(words * 2)..setRange(0, words, _bloomWords, childBloom),
          _descent(chain),
          _epoch,
          _pass,
          _restyles,
        ),
      );
    }
    // Last, so the children the first letter is looked for in can be
    // styled below the frontier kept for them.
    if (_html?.syncsFirstLetters ?? false) {
      _html?.syncFirstLetter(node, styleId, 0, chain);
    }
  }

  bool _hasElementChild(int node) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) return true;
      child = arena.flatNextSibling(child);
    }
    return false;
  }

  /// What the children of the styled [node] need to be styled on their
  /// own, worked out from the root when what was kept is out of date.
  _Frontier _frontierOf(int node) {
    final known = _frontiers[node];
    if (known != null && _holds(known, node)) return known;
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
    var chain = switch (_byChain) {
      true => PathTrie.root,
      false => PathTrie.none,
    };
    for (var index = ancestors.length - 1; index >= 0; index--) {
      final ancestor = ancestors[index];
      if (!arena.isElement(ancestor)) {
        if (ancestor != 0) chain = PathTrie.none;
        continue;
      }
      final own = _childChain(chain, ancestor, bloom);
      bloom = _extendBloom(bloom, ancestor);
      chain = _descent(own);
    }
    final frontier = _Frontier(
      Int32List(words * 2)..setRange(0, words, _bloomWords, bloom),
      chain,
      _epoch,
      _pass,
      _restyles,
    );
    _bloomWords = saved;
    _keepFrontier(node, frontier);
    return frontier;
  }

  bool _holds(_Frontier frontier, int node) {
    if (frontier.epoch != _epoch) return false;
    if (frontier.restyles == _restyles) return true;
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (cursor < _restyledIn.length && _restyledIn[cursor] > frontier.pass) {
        return false;
      }
      cursor = _styleParent(cursor);
    }
    return true;
  }

  /// Gives the elements styled while layout ran their generated boxes, and
  /// runs counters over what was styled since. Returns the elements whose
  /// boxes came, went or got new text, so layout measures them again.
  List<int> flushHeldBoxes() => _html?.flushHeldBoxes() ?? const [];

  List<int> _flushHeldBoxes() {
    if (holdNewBoxes) return const [];
    final held = List.of(_heldBoxes);
    _heldBoxes.clear();
    final changed = <int>[];
    final saved = _bloomWords;
    try {
      for (final element in held) {
        if (_isUnstyled(element)) continue;
        final parent = _styleParent(element);
        if (parent == DocumentArena.noNode) continue;
        const words = AncestorBloom.words;
        final frontier = _frontierOf(parent);
        _bloomWords = _demandWords..setRange(0, words, frontier.words);
        final chain = _childChain(frontier.chain, element, 0);
        final before = arena.pseudoOf(element, before: true);
        final after = arena.pseudoOf(element, before: false);
        _syncPseudo(element, arena.styleId[element], 0, chain);
        if (before != arena.pseudoOf(element, before: true) ||
            after != arena.pseudoOf(element, before: false)) {
          changed.add(element);
        }
      }
    } finally {
      _bloomWords = saved;
    }
    final count = _usesCounters && (_countsOnDemand || changed.isNotEmpty);
    _countsOnDemand = false;
    if (_html case final html? when count && html.counters.run()) {
      changed.addAll(html.counters.changedBoxes);
    }
    return changed;
  }

  /// Whether an element styled on demand since counters last ran sets or
  /// shows a counter. One that does neither leaves every counter as it was,
  /// so the walk over the whole document that counters take is not run
  /// again for it: w3.org's specifications ran it after each idle slice of
  /// their load, a sixth of the slice.
  var _countsOnDemand = false;

  static bool _counts(ComputedStyle style) =>
      style.display == Kw.listItem ||
      style.rawAtom(Prop.counterReset) >= 0 ||
      style.rawAtom(Prop.counterSet) >= 0 ||
      style.rawAtom(Prop.counterIncrement) >= 0;

  /// Whether a generated box of [element] sets or shows a counter.
  bool _countedPseudo(int element) {
    for (final before in const [true, false]) {
      final box = arena.pseudoOf(element, before: before);
      if (box == DocumentArena.noNode) continue;
      final style = pool[arena.styleId[box]];
      if (_counts(style)) return true;
      final content = style.rawAtom(Prop.content);
      if (content >= 0 && arena.atoms.resolve(content).contains('counter')) {
        return true;
      }
    }
    return false;
  }

  /// Marks [root] and what is below it in the flat tree as waiting. With
  /// [makeBoxes], an element a `::before` or `::after` rule with `content`
  /// may match gets an empty box now, so styling it under layout fills a
  /// box in place instead of growing the tree.
  void _markUnstyled(int root, {bool makeBoxes = false}) {
    final stack = [root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node >= _unstyled.length) {
        _unstyled = Uint8List(arena.length + 256)
          ..setRange(0, _unstyled.length, _unstyled);
      }
      final fresh = _unstyled[node] == 0;
      if (fresh) {
        _unstyled[node] = 1;
        _unstyledCount++;
      }
      arena.dirtyFlags[node] &= ~_styleBits;
      // An element marked before got its boxes then; a change since that
      // could give it one restyles it when it is read.
      if (fresh && makeBoxes && arena.isElement(node)) _makeBoxes(node);
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        stack.add(child);
        child = arena.flatNextSibling(child);
      }
    }
  }

  void _makeBoxes(int element) {
    for (final before in const [true, false]) {
      final rules = switch (before) {
        true => _beforeBoxes,
        false => _afterBoxes,
      };
      if (arena.pseudoOf(element, before: before) != DocumentArena.noNode) {
        continue;
      }
      if (!rules.matchesAny(arena, element)) continue;
      final box = arena.createPseudo(element, before: before, text: '');
      // Read before its element is styled, the box styles that first.
      for (final node in [box, arena.firstChildIdx[box]]) {
        if (node == DocumentArena.noNode) continue;
        if (node >= _unstyled.length) {
          _unstyled = Uint8List(arena.length + 256)
            ..setRange(0, _unstyled.length, _unstyled);
        }
        if (_unstyled[node] != 0) continue;
        _unstyled[node] = 1;
        _unstyledCount++;
      }
    }
  }

  /// A box made ahead is styled with its element: once it is, the box no
  /// longer waits.
  void _settleBox(int box) {
    if (box == DocumentArena.noNode) return;
    if (_isUnstyled(box)) _unmark(box);
    final content = arena.firstChildIdx[box];
    if (content != DocumentArena.noNode && _isUnstyled(content)) {
      _unmark(content);
    }
  }

  late RuleReach _beforeBoxesReach = RuleReach(matcher);
  late RuleReach _afterBoxesReach = RuleReach(matcher);

  RuleReach get _beforeBoxes {
    _settleReaches();
    return _beforeBoxesReach;
  }

  RuleReach get _afterBoxes {
    _settleReaches();
    return _afterBoxesReach;
  }

  EstimateRisk get _risk {
    _settleReaches();
    return _riskReach;
  }

  /// Whether [_risk] and the boxes' reaches are to be worked out again from
  /// the index, which only styling left for later needs: a document styled
  /// whole, as a standalone picture, never looks its rules over for them.
  var _reachesStale = true;

  void _settleReaches() {
    if (!_reachesStale) return;
    _reachesStale = false;
    _riskReach.clear();
    _beforeBoxesReach.clear();
    _afterBoxesReach.clear();
    for (final entry in _beforeContent.everything.entries) {
      _beforeBoxesReach.add(entry.rule.selector);
      stats.reachRules++;
    }
    for (final entry in _afterContent.everything.entries) {
      _afterBoxesReach.add(entry.rule.selector);
      stats.reachRules++;
    }
    for (final set in [_index, _beforeIndex, _afterIndex, _markerIndex]) {
      for (final entry in set.everything.entries) {
        _riskReach.addRule(entry.rule);
        stats.reachRules++;
      }
    }
  }

  /// The custom properties [node] passes to its children, for
  /// [instanceStyle].
  Map<int, String> customScopeOf(int node) {
    if (_html case final html?) return html.customScopeOf(node);
    _prepareSvg();
    return _customScopeOf(node);
  }

  Map<int, String> _htmlCustomScopeOf(int node) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    return _customScopeOf(node);
  }

  final Map<(int, int), _Instance> _instances = {};

  /// The ancestor filter of each element whose children a `<use>` copy
  /// styled, for [StyleEngine.svg]; see [_SvgCascade].
  final Map<int, Int32List> _svgAncestors = {};

  /// The style [node] has in the copy a `<use>` element shows: matched by
  /// the rules where [node] stands, but inheriting, custom properties
  /// included, from [parentStyleId] and [parentScope], the style and scope
  /// of what holds the copy. Returns the style's id and the scope the copy's
  /// children inherit. Nothing of [node]'s own style changes.
  (int, Map<int, String>) instanceStyle(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
  ) {
    if (_html case final html?) {
      return html.instanceStyle(node, parentStyleId, parentScope);
    }
    _prepareSvg();
    return _remembered(node, parentStyleId, parentScope) ??
        _svgInstanceStyle(node, parentStyleId, parentScope);
  }

  /// The style and scope [instanceStyle] gave [node] under [parentStyleId]
  /// and [parentScope] before, while they still hold.
  (int, Map<int, String>)? _remembered(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
  ) {
    if (_instances[(node, parentStyleId)] case final known?
        when identical(known.parentScope, parentScope) &&
            known.epoch == _epoch &&
            known.restyles == _restyles) {
      return (known.styleId, known.scope);
    }
    return null;
  }

  /// Keeps what [instanceStyle] gave [node].
  void _rememberInstance(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
    int styleId,
    Map<int, String> scope,
  ) {
    if (_instances.length > 4096) _instances.clear();
    _instances[(node, parentStyleId)] = _Instance(
      parentScope,
      _epoch,
      _restyles,
      styleId,
      scope,
    );
  }

  (int, Map<int, String>) _htmlInstanceStyle(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
  ) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    if (_remembered(node, parentStyleId, parentScope) case final known?) {
      return known;
    }
    const words = AncestorBloom.words;
    final frontier = _frontierOf(_styleParent(node));
    final savedWords = _bloomWords;
    _bloomWords = Int32List(words * 2)..setRange(0, words, frontier.words);
    final chain = _childChain(frontier.chain, node, 0);
    final ownScope = _customScopeOf(node);
    final styleId = _compute(
      node,
      parentStyleId,
      0,
      chain,
      plain: true,
      parentScopeOverride: parentScope,
    );
    final scope = _customScopeOf(node);
    _scopes[node] = ownScope;
    _bloomWords = savedWords;
    _rememberInstance(node, parentStyleId, parentScope, styleId, scope);
    return (styleId, scope);
  }

  /// The longhands [declaration], which holds `var()`, sets on [node] once
  /// its variables take [node]'s values, or `null` when one has none, as
  /// for the declarations of an `@position-try` rule the node tries.
  List<LonghandValue>? resolveDeferred(int node, Declaration declaration) {
    final scope = customScopeOf(node);
    final substituted = _substitute(
      declaration.raw,
      (atom) => scope[atom] ?? _registered[atom],
      0,
    );
    if (substituted == null) return null;
    return _expand(declaration, substituted);
  }

  /// The longhands [declaration] sets when its value reads [text] whatever
  /// its variables are, as `initial` to learn the properties it covers.
  List<LonghandValue>? resolveDeferredAs(
    Declaration declaration,
    String text,
  ) => _expand(declaration, text);

  /// The properties an `!important` declaration of a rule [node] matches
  /// or of its style attribute sets, as longhands on the sides the
  /// element's writing mode gives flow-relative ones. Declarations that
  /// are applied over the author's own, as those of `@position-try`, give
  /// way to these.
  Set<int> importantPropsOf(int node) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    final saved = _bloomWords;
    // Every ancestor test passes: the full match decides.
    _bloomWords = Int32List(AncestorBloom.words * 2)
      ..fillRange(0, AncestorBloom.words * 2, -1);
    try {
      _gather(node, 0, PathTrie.none);
    } finally {
      _bloomWords = saved;
    }
    final parentNode = arena.flatParent(node);
    final parent = switch (arena.isElement(parentNode)) {
      true => pool[arena.styleId[parentNode]],
      false => pool[pool.initialId],
    };
    _collectAssignments(_customScopeOf(node), _inlineBlock(node), null);
    _placeLogical(parent);
    return {
      for (var index = _importantFrom; index < _assignedProps.length; index++)
        _assignedProps[index],
    };
  }

  Map<int, String> _customScopeOf(int node) {
    if (node < 0 || node >= _scopes.length) return _emptyScope;
    return _scopes[node] ?? _emptyScope;
  }

  /// The computed value of the custom property [name] on [node], or `null`
  /// when it has none. A registered property computes to its syntax, and a
  /// value that does not match it gives way to the initial value.
  String? customPropertyOf(int node, String name) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    final atom = arena.atoms.lookup(name);
    if (atom < 0) return null;
    final initial = _registered[atom];
    final raw = _customScopeOf(node)[atom] ?? initial;
    if (raw == null) return null;
    final syntax = _syntaxes[atom];
    if (syntax == null) return raw.trim();
    final basis = (
      fontSize: styleOf(node).fontSize,
      rootFontSize: _rootFontSize,
      viewportWidth: _environment.width,
      viewportHeight: _environment.height,
    );
    final computed = RegisteredValue.compute(syntax, raw, basis);
    if (computed != null || initial == null) return computed;
    return RegisteredValue.compute(syntax, initial, basis) ?? initial.trim();
  }

  /// The names of the custom properties [node] has a value for: those set
  /// on it or inherited, then the registered ones left at their initial
  /// value.
  List<String> customPropertyNamesOf(int node) {
    _prepare();
    if (_unstyledCount != 0 && _isUnstyled(node)) _html?.styleOnDemand(node);
    final scope = _customScopeOf(node);
    return [
      for (final atom in scope.keys)
        if (atom != _dirtyScope) arena.atoms.resolve(atom),
      for (final atom in _registered.keys)
        if (!scope.containsKey(atom)) arena.atoms.resolve(atom),
    ];
  }

  /// Parses [css] as the next author stylesheet, in source order after the
  /// ones already added, and returns it.
  ///
  /// A [scope] other than `0` is a shadow root: the sheet styles only the
  /// elements of that shadow tree, its `:host` and what it slots.
  StyleSheet addAuthorSheet(String css, {int scope = 0}) {
    final sheet = parseSheet(css);
    if (sheet.stopped case final stopped?) _stoppedBy(stopped);
    keyframes.addAll(sheet.keyframes);
    positionTry.addAll(sheet.positionTry);
    for (final MapEntry(key: family, value: values)
        in sheet.fontFeatureValues.entries) {
      (fontFeatureValues[family] ??= {}).addAll(values);
    }
    _authorSheets.add(_AuthorSheet(sheet, scope, _nextOrder));
    _nextOrder += sheet.rules.length;
    _indexStale = true;
    _sheetsVersion++;
    return sheet;
  }

  /// Budgets that cut work short here, each once, for a host that shows
  /// them.
  final List<BudgetExceeded> budgetStops = [];

  /// Told as each of [budgetStops] is added.
  BudgetReporter? onBudget;

  void _stoppedBy(BudgetExceeded stopped) {
    final known = budgetStops.any(
      (earlier) => earlier.budget == stopped.budget,
    );
    if (known) return;
    budgetStops.add(stopped);
    onBudget?.call(stopped);
  }

  /// Parses [css] as [StyleSheetParser.parse] does, through the sheets of
  /// the process already parsed, without adding it.
  StyleSheet parseSheet(String css, {int firstOrder = 0}) =>
      _sheetCache.parse(parser, css, firstOrder: firstOrder);

  /// After [clearAuthorSheets] and the author sheets added again, keeps the
  /// rule index when it still holds for them, and returns true; the
  /// elements the change can restyle are then flagged for [resolveDirty].
  /// Returns false when the index must be built again and every element
  /// restyled.
  ///
  /// Sheets read again from the same text are the same parsed sheets, so a
  /// page that read its sheets after a change that changed none of them,
  /// such as a `<link>` whose file has not arrived, keeps everything. A
  /// sheet put among the others, as a page that styles its components from
  /// script adds a `<style>` for each (github.com's React views and custom
  /// elements do, a few rules at a time, while the page loads), has its
  /// rules filed into the index where it stands, and only the elements its
  /// rules can name are restyled: those of its shadow tree, or those
  /// carrying an id, class, tag or attribute a rule asks for.
  bool keepIndex() {
    if (!_indexStale) return true;
    if (_indexedQuirks != _quirksMode) return false;
    final old = _indexedSheets;
    final fresh = _authorSheets;
    final added = <int>[];
    var kept = 0;
    for (var index = 0; index < fresh.length; index++) {
      final now = fresh[index];
      final matches =
          kept < old.length &&
          identical(now.sheet, old[kept].sheet) &&
          now.scope == old[kept].scope;
      if (!matches) {
        added.add(index);
        continue;
      }
      now.base = old[kept].base;
      kept++;
    }
    // A sheet left or moved: what it matched is not known here.
    if (kept < old.length) return false;
    final isAdded = {...added};
    for (final index in added) {
      if (!_fitsInPlace(fresh, index, isAdded)) return false;
    }
    if (!added.every((index) => _staysSimple(fresh[index].sheet))) {
      return false;
    }
    if (added.isNotEmpty) {
      _indexAdded([for (final index in added) fresh[index]]);
    }
    _indexStale = false;
    return true;
  }

  /// Gives the sheet at [index] of [sheets], which was not indexed, a base
  /// in the room after the sheet before it, if its rules fit there before
  /// the next indexed sheet; [added] holds the others not indexed.
  bool _fitsInPlace(List<_AuthorSheet> sheets, int index, Set<int> added) {
    final start = switch (index) {
      0 => _firstAuthorOrder,
      _ => sheets[index - 1].end,
    };
    var limit = _maxOrder;
    for (var next = index + 1; next < sheets.length; next++) {
      if (added.contains(next)) continue;
      limit = sheets[next].base;
      break;
    }
    final sheet = sheets[index];
    sheet.base = start;
    return sheet.end <= limit;
  }

  /// Whether the rules of [sheet] can be filed into a built index: nothing
  /// in it is matched across elements or remembered for the whole page.
  bool _staysSimple(StyleSheet sheet) =>
      !sheet.hasSiblingCombinators &&
      !sheet.hasRelational &&
      sheet.contexts.isEmpty &&
      sheet.hasBases.isEmpty &&
      sheet.siblingBases.isEmpty &&
      sheet.propertyRules.isEmpty &&
      sheet.rules.every(
        (rule) =>
            rule.container.isEmpty &&
            rule.scope == null &&
            !_blockCounts(rule.block),
      );

  /// Whether [block] resets, sets or increments a counter, or shows one in
  /// `content`: `list-item` is counted without any counter property.
  bool _blockCounts(DeclarationBlock block) {
    if (block.setsCounters) return true;
    if (!block.setsContent) return false;
    for (final declaration in block.declarations) {
      final text = switch (declaration.value) {
        final value? when declaration.prop == Prop.content =>
          switch (value.kind) {
            ValueKind.atom => arena.atoms.resolve(value.number.toInt()),
            _ => '',
          },
        _ when declaration.name == 'content' => declaration.raw,
        _ => '',
      };
      if (text.contains('counter')) return true;
    }
    return false;
  }

  /// Files the rules of [added], sheets put among those indexed, as
  /// [_rebuildIndex] files them, but as rules matched for every element
  /// rather than once per chain, which needs no other part of the index
  /// built again; and flags the elements they can match.
  void _indexAdded(List<_AuthorSheet> added) {
    _settleReaches();
    var states = _stateMask;
    for (final scoped in added) {
      states |= scoped.sheet.stateMask;
      final origin = switch (scoped.scope) {
        0 => 2,
        _ => 1,
      };
      for (final rule in scoped.sheet.rules) {
        _risk.addRule(rule);
        final (set, content, boxes) = switch (rule.selector.pseudoElement) {
          PseudoElement.before => (_beforeIndex, _beforeContent, _beforeBoxes),
          PseudoElement.after => (_afterIndex, _afterContent, _afterBoxes),
          PseudoElement.marker => (_markerIndex, null, null),
          PseudoElement.backdrop => (_backdropIndex, null, null),
          PseudoElement.placeholder => (_placeholderIndex, null, null),
          PseudoElement.selection => (_selectionIndex, null, null),
          PseudoElement.firstLetter => (_firstLetterIndex, null, null),
          PseudoElement.firstLine => (_firstLineIndex, null, null),
          PseudoElement.sliderTrack => (_trackIndex, null, null),
          PseudoElement.sliderThumb => (_thumbIndex, null, null),
          _ => (_index, null, null),
        };
        set.addVolatile(rule, origin, scoped.scope, scoped.base, _environment);
        if (content == null || boxes == null || !rule.block.setsContent) {
          continue;
        }
        content.addVolatile(
          rule,
          origin,
          scoped.scope,
          scoped.base,
          _environment,
        );
        boxes.add(rule.selector);
      }
    }
    // The rules indexed before keep their media answers, as the environment
    // did not change: going over all of them again took github.com 2 ms a
    // sheet, and a rule of the new sheet that switched off forgot what
    // every chain of ancestors matched, which the restyle after then
    // worked out again for each.
    _notePseudoSets();
    _stateMask = states;
    arena.controls.restylesAncestors = states & 8 != 0;
    _invalidationStale = true;
    _indexedSheets = List.of(_authorSheets);
    _epoch++;
    _shareCache.clear();
    _scopeMemo.clear();
    for (final scoped in added) {
      _flagSheetReach(scoped);
    }
  }

  /// Flags for restyle the elements the rules of [scoped] can match: the
  /// host of its shadow tree and what is below it, or each element that
  /// carries what a rule's subject asks for; every element when a rule asks
  /// for nothing such.
  void _flagSheetReach(_AuthorSheet scoped) {
    if (scoped.scope != 0) {
      final host = arena.shadow.hostOf(scoped.scope);
      if (host != DocumentArena.noNode) {
        arena.markDirty(host, DirtyFlags.style);
      }
      return;
    }
    final ids = <int>{};
    final classes = <int>{};
    final tags = <int>{};
    final attributes = <int>{};
    for (final rule in scoped.sheet.rules) {
      final subject = rule.selector.subject;
      if (subject.id != 0) {
        ids.add(subject.id);
      } else if (subject.classes.isNotEmpty) {
        classes.add(subject.classes.first);
      } else if (subject.tag >= 0) {
        tags.add(subject.tag);
      } else if (subject.attributes.isNotEmpty) {
        attributes.add(subject.attributes.first.name);
      } else {
        _flagEveryElement();
        return;
      }
    }
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      final reached =
          tags.contains(arena.tagAtom[node]) ||
          ids.contains(arena.idAtom[node]) ||
          _carriesClass(node, classes) ||
          attributes.any((name) => arena.hasAttribute(node, name));
      if (reached) arena.markDirty(node, DirtyFlags.style);
    }
  }

  /// Flags each top element, which restyles everything below it.
  void _flagEveryElement() {
    var child = arena.firstChildIdx[0];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) arena.markDirty(child, DirtyFlags.style);
      child = arena.nextSiblingIdx[child];
    }
  }

  bool _carriesClass(int node, Set<int> classes) {
    if (classes.isEmpty) return false;
    final start = arena.classStart[node];
    final count = arena.classCount[node];
    for (var index = start; index < start + count; index++) {
      if (classes.contains(arena.classPool[index])) return true;
    }
    return false;
  }

  /// Where the author sheets' rules start in source order, and the most
  /// room the index leaves before the first sheet and after each for one
  /// put there later.
  int get _firstAuthorOrder => _userAgent.rules.length + _quirks.rules.length;
  static const _roomAfterSheet = 0x10000;

  /// Source order must fit the bits [IndexedRule] keeps of it.
  static const _maxOrder = 0x3FFFFF;

  /// Drops every author stylesheet.
  void clearAuthorSheets() {
    _authorSheets.clear();
    keyframes.clear();
    positionTry.clear();
    fontFeatureValues.clear();
    _nextOrder = _userAgent.rules.length + _quirks.rules.length;
    _indexStale = true;
    _sheetsVersion++;
  }

  /// The `@keyframes` rules of the author sheets, by name.
  final Map<String, List<Keyframe>> keyframes = {};

  /// The `@position-try` rules of the author sheets, by name.
  final Map<String, List<Declaration>> positionTry = {};

  /// What the `@font-feature-values` rules of the author sheets name, as
  /// [StyleSheet.fontFeatureValues] keeps it.
  final Map<String, Map<String, List<int>>> fontFeatureValues = {};

  /// Whether any element is an anchor, so layout looks for anchors.
  bool usesAnchors = false;

  /// Values an animation sets on nodes right now, applied after everything
  /// but `!important` declarations. A [StyleEngine.svg] applies none.
  final Map<int, DeclarationBlock> animationOverrides = {};

  /// For nodes an animation overrides: the style they would have without
  /// the override, so a class change under a running animation is seen.
  final Map<int, int> baseStyleId = {};

  /// Told after a node was styled: its old and new style ids, and whether it
  /// had never been styled before. Animations start from here.
  void Function(int node, int oldStyleId, int newStyleId, bool isFirst)?
  onStyleChanged;

  /// Told when a node's style became another one, even one only painting
  /// tells apart, with the old and new style ids, so what was drawn from
  /// the old one is let go.
  void Function(int node, int oldStyleId, int newStyleId)? onRestyle;

  /// Whether any element floats, so layout must track float exclusions.
  bool usesFloats = false;

  /// The advance of `0` in the font of a style, in pixels, which `ch`
  /// resolves against, as Chrome measures it in the element's first font.
  /// The style it is handed is read at once and never kept: it is the
  /// element being styled. Without one, `1ch` is [defaultChEms] of the
  /// font size.
  double Function(ComputedStyle font)? zeroAdvance;

  /// The x-height of the first font of a style, in pixels, which `ex`
  /// resolves against; read at once as [zeroAdvance] is, and restyled with
  /// it when the fonts change. Without one, `1ex` is [defaultExEms] of the
  /// font size.
  double Function(ComputedStyle font)? xHeight;

  /// The normal line height of the font of a style, in pixels, which `lh`
  /// resolves against when the line height is `normal`; read at once as
  /// [zeroAdvance] is, and restyled with it when the fonts change. Without
  /// one it is [defaultLineHeightEms] of the font size.
  double Function(ComputedStyle font)? normalLineHeight;

  /// Whether a style read [zeroAdvance], so a change of the page's fonts
  /// restyles it.
  bool get readsZeroAdvance => _zeroReaders.isNotEmpty;

  /// The elements whose styles read [zeroAdvance].
  final Set<int> _zeroReaders = {};

  /// Whether the element being styled read [zeroAdvance].
  var _readZeroAdvance = false;

  /// Flags the elements whose styles measured `ch` to be restyled, for when
  /// the page's fonts changed and `0` may have another width.
  void remeasureZeroAdvance() {
    for (final node in _zeroReaders) {
      if (node >= arena.length || !arena.isElement(node)) continue;
      arena.markDirty(node, DirtyFlags.style);
    }
  }

  /// Whether any element writes in vertical lines, so layout must look for
  /// boxes whose lines run across their parent's.
  bool usesVerticalWriting = false;

  /// Whether any positioned element has a negative `z-index`, so painting
  /// must keep such boxes behind the content of their stacking context.
  bool usesNegativeZIndex = false;

  /// Whether any element sets `perspective`, `transform-style: preserve-3d`
  /// or `backface-visibility: hidden`, so painting must follow 3D rendering
  /// contexts; a page without them paints each transform on its own.
  bool uses3D = false;

  /// Whether any resolved length used `vw` or `vh`, so a viewport resize
  /// changes computed values.
  var _usesViewportUnits = false;

  /// Moves each time a length is resolved against the viewport, so a style
  /// computation can tell whether it read one.
  var _viewportReads = 0;

  /// How deep in [_compute] the engine is: a viewport read outside it
  /// belongs to no element.
  var _computeDepth = 0;

  /// Whether a value was resolved against the viewport outside the styling
  /// of an element, which a resize can only bring up to date by restyling
  /// everything.
  var _viewportReadOutside = false;

  /// The elements whose last computed style, or that of one of their
  /// generated boxes, read the viewport: what a resize that flips no rule
  /// restyles. It may hold elements that no longer do.
  final Set<int> _viewportNodes = {};

  /// The element being styled and whether a length of it was resolved against
  /// its container, which keeps the result from being shared with elements
  /// in other containers.
  var _styledNode = -1;
  var _usedContainerUnits = false;

  /// Changes what media queries and viewport units see. Returns whether
  /// styles must be redone: a resize that flips no media rule and meets no
  /// viewport unit costs nothing. See [applyEnvironment].
  bool setEnvironment(MediaEnvironment environment) =>
      applyEnvironment(environment) != EnvironmentChange.none;

  /// Changes what media queries and viewport units see and says what that
  /// changes. When values computed from viewport units move, or rules whose
  /// subject names a tag, id or class switch on or off, the elements those
  /// may restyle are flagged and [resolveDirty] restyles them and what
  /// inherits from them; otherwise [resolveAll] is needed.
  EnvironmentChange applyEnvironment(MediaEnvironment environment) {
    if (environment == _environment) return EnvironmentChange.none;
    final before = _environment;
    final resized =
        environment.width != _environment.width ||
        environment.height != _environment.height;
    _environment = environment;
    final switched = <IndexedRule>[];
    var rulesChanged = _index.applyEnvironment(environment, switched: switched);
    for (final set in [_beforeIndex, _afterIndex]) {
      if (set.applyEnvironment(environment, switched: switched)) {
        rulesChanged = true;
      }
    }
    for (final set in [_beforeContent, _afterContent]) {
      set.applyEnvironment(environment, switched: switched);
    }
    final schemeChanged = colorSchemes.environmentChanged(before, _rootNode());
    final unitsChanged = resized && _usesViewportUnits;
    if (!rulesChanged && !unitsChanged && !schemeChanged) {
      return EnvironmentChange.none;
    }
    _shareCache.clear();
    final unitsFlagged = !unitsChanged || !_viewportReadOutside;
    final subjects = switch (schemeChanged || !unitsFlagged) {
      true => null,
      false => SwitchedSubjects.of(switched),
    };
    if (subjects == null) return EnvironmentChange.all;
    if (unitsChanged) {
      for (final node in _viewportNodes) {
        if (node >= arena.length || !arena.isElement(node)) continue;
        arena.markDirty(node, DirtyFlags.ownStyle);
      }
    }
    if (!subjects.isEmpty) {
      for (var node = 0; node < arena.length; node++) {
        if (!arena.isElement(node) || !subjects.mayMatch(arena, node)) {
          continue;
        }
        arena.markDirty(node, DirtyFlags.ownStyle);
      }
    }
    return EnvironmentChange.flagged;
  }

  /// Tells the engine layout has run. Containers whose settled size changes
  /// an `@container` answer have their subtrees queued for restyle; returns
  /// whether any did, in which case the caller calls [resolveDirty] and lays
  /// out again.
  bool updateContainerQueries() {
    if (_indexStale) return false;
    return _html?.containers.update() ?? false;
  }

  /// Forgets what was worked out for the nodes from [first] on, which the
  /// document is about to drop to parse its markup again from there
  /// ([DocumentArena.truncate]): the nodes the parse puts in their place
  /// are styled as new ones. It goes over the dropped nodes alone.
  void forgetFrom(int first) {
    _viewportNodes.removeWhere((node) => node >= first);
    final end = arena.length;
    for (var node = first; node < end; node++) {
      _everStyled.remove(node);
      _markers.remove(node);
      _markerContents.remove(node);
      _backdrops.remove(node);
      _placeholders.remove(node);
      _selections.remove(node);
      _tracks.remove(node);
      _thumbs.remove(node);
      _firstLines.remove(node);
      _firstLetters.remove(node);
      _firstLetterTexts.remove(node);
      _letterBlocks.remove(node);
      _letterOwners.remove(node);
      _frontiers.remove(node);
      animationOverrides.remove(node);
      baseStyleId.remove(node);
    }
    if (_letterBlocks.isNotEmpty) {
      // A block before them whose letter stood in a dropped node holds
      // none until it is synced again.
      _letterBlocks.updateAll(
        (_, holder) => switch (holder >= first) {
          true => DocumentArena.noNode,
          false => holder,
        },
      );
    }
    _heldBoxes.removeWhere((node) => node >= first);
    if (_scopes.length > first) _scopes.length = first;
    if (_parentReaders.length > first) {
      _parentReaders.fillRange(first, math.min(end, _parentReaders.length), 0);
    }
    if (_restyledIn.length > first) {
      _restyledIn.fillRange(first, math.min(end, _restyledIn.length), 0);
    }
    for (var node = first; node < math.min(end, _unstyled.length); node++) {
      if (_unstyled[node] == 0) continue;
      _unstyled[node] = 0;
      _unstyledCount--;
    }
    _html?.containers.forgetFrom(first);
    _html?.contexts.forgetFrom(first);
    styleAttributes.forgetFrom(first);
    _ownNode = DocumentArena.noNode;
  }

  /// Restyles every element.
  void resolveAll() {
    if (_html case final html?) return html.resolveAll();
    _resolveSvg();
  }

  void _htmlResolveAll() {
    _prepare();
    flushHeldBoxes();
    if (arena.length == 0) return;
    _passStyled = 0;
    _visitWithMemo(_Mode.all);
    if (_settleSchemes()) _restyleEverything();
    _firstPass = false;
    _html?.runCounters();
    arena.pipelineDirtyMask &= ~DirtyFlags.style;
  }

  /// Flags every element for the restyle [resolveAll] would do now, for a
  /// pass that runs later, a slice at a time or at once.
  void flagAll() {
    if (arena.length == 0) return;
    var child = arena.firstChildIdx[0];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) arena.markDirty(child, DirtyFlags.style);
      child = arena.nextSiblingIdx[child];
    }
  }

  /// Restyles only dirty subtrees. Returns whether any element changed.
  bool resolveDirty() {
    if (arena.pipelineDirtyMask & DirtyFlags.style == 0) return false;
    _prepare();
    flushHeldBoxes();
    if (arena.length == 0) return false;
    final before = stats.nodesStyled;
    // `:has()` and sibling selectors flag the few elements whose answer may
    // have moved; the elements below them follow when it did.
    _visitWithMemo(_Mode.none);
    if (_settleSchemes()) _restyleEverything();
    final counted = _html?.runCounters() ?? false;
    arena.pipelineDirtyMask &= ~DirtyFlags.style;
    return counted || stats.nodesStyled != before;
  }

  /// Styles a newly parsed document a slice at a time: elements in document
  /// order until [budget] is used, the rest left flagged for the next call.
  /// Returns whether every element is styled. For a document whose elements
  /// are all flagged, as after a parse; restyles after a change go through
  /// [resolveDirty], which also finishes a sliced pass.
  bool resolveSlice(Duration budget) => restyleSlice(budget, sliceIndex: false);

  /// [resolveDirty], or with [everything] [resolveAll], a slice of time at
  /// a time: elements in document order until [budget] is used, what is
  /// left flagged for the next call, which goes on from there. Returns
  /// whether the pass is done. Elements the pass owed a restyle to through
  /// their parents when it stopped are flagged for one of their own, so a
  /// pass that stops anywhere gives what one pass gives. [resolveDirty]
  /// finishes a pass in one go. With [sliceIndex] a rule index built again
  /// is cut into slices too; a page styled for its first paint builds it
  /// at once, which leaves the page it replaces on screen for less time.
  bool restyleSlice(
    Duration budget, {
    bool everything = false,
    bool sliceIndex = true,
  }) {
    final flagged = arena.pipelineDirtyMask & DirtyFlags.style != 0;
    if (!everything && !flagged) return true;
    var micros = budget.inMicroseconds;
    if (_indexStale && sliceIndex) {
      // The index is built a slice at a time too; the restyle takes what
      // is left of the slice it is done in.
      final clock = Stopwatch()..start();
      if (!_buildIndex(micros)) {
        // What the pass was asked to restyle waits for the next slice.
        if (everything) flagAll();
        arena.pipelineDirtyMask |= DirtyFlags.style;
        return false;
      }
      micros -= clock.elapsedMicroseconds;
      if (micros < 0) micros = 0;
    }
    _prepare();
    flushHeldBoxes();
    if (arena.length == 0) return true;
    _sliceMicros = micros;
    _sliceChecks = 0;
    _sliceInterrupted = false;
    _sliceClock
      ..reset()
      ..start();
    var interrupted = false;
    try {
      if (everything) _passStyled = 0;
      _visitWithMemo(switch (everything) {
        true => _Mode.all,
        false => _Mode.none,
      });
    } finally {
      interrupted = _sliceInterrupted;
      _sliceInterrupted = false;
      _sliceMicros = -1;
      _sliceClock.stop();
    }
    if (interrupted) {
      arena.pipelineDirtyMask |= DirtyFlags.style;
      return false;
    }
    if (_settleSchemes()) _restyleEverything();
    if (everything) _firstPass = false;
    _html?.runCounters();
    arena.pipelineDirtyMask &= ~DirtyFlags.style;
    return true;
  }

  /// [resolveDirty] in document order as far as the end of [last]'s
  /// subtree in the flat tree: [last], its ancestors, the elements before
  /// it and the ones inside it get the styles one pass gives them, the rest
  /// stays flagged for a later pass, as when a sliced pass stops there.
  /// Returns whether no restyle is left. A script's read of one element's
  /// style or geometry needs only what comes before it and around it, not
  /// the rest of a restyle the view would cut into frames.
  ///
  /// With [chainOnly] it restyles [last] and its flat-tree ancestors and
  /// leaves everything else, flagged as it was, for a later pass: the style
  /// of an element follows from its ancestors' alone, so a computed-style
  /// read, or a geometry read of an element that turns out not shown,
  /// needs no more.
  bool restyleThrough(int last, {bool chainOnly = false}) {
    if (arena.pipelineDirtyMask & DirtyFlags.style == 0) return true;
    if (last <= 0 || last >= arena.length) {
      resolveDirty();
      return true;
    }
    var cursor = last;
    while (cursor > 0) {
      _stopChain.add(cursor);
      cursor = arena.flatParent(cursor);
    }
    _stopAfter = last;
    _chainOnly = chainOnly;
    try {
      return restyleSlice(_unlimited, sliceIndex: false);
    } finally {
      _stopChain.clear();
      _stopAfter = DocumentArena.noNode;
      _chainOnly = false;
    }
  }

  static const Duration _unlimited = Duration(days: 1);

  /// The flat-tree ancestors of the element a [restyleThrough] pass stops
  /// after, and that element: the pass is past it once it leaves one.
  final Set<int> _stopChain = {};

  /// The element a [restyleThrough] pass stops after.
  var _stopAfter = DocumentArena.noNode;

  /// Whether the [restyleThrough] pass running restyles only the chain of
  /// elements down to [_stopAfter].
  var _chainOnly = false;

  /// The time a [resolveSlice] pass may take, or `-1` outside one.
  var _sliceMicros = -1;
  var _sliceChecks = 0;
  var _sliceInterrupted = false;
  final Stopwatch _sliceClock = Stopwatch();

  /// Whether the slice is used up; the clock is read every few elements.
  bool _outOfSlice() {
    if (_sliceInterrupted) return true;
    if (_sliceMicros < 0 || ++_sliceChecks & 31 != 0) return false;
    _sliceInterrupted = _sliceClock.elapsedMicroseconds >= _sliceMicros;
    return _sliceInterrupted;
  }

  void _visitWithMemo(_Mode mode) {
    _pass++;
    _visiting = true;
    matcher.beginPass();
    final chain = switch (_byChain) {
      true => PathTrie.root,
      false => PathTrie.none,
    };
    try {
      _visit(0, mode, 0, pool.initialId, chain);
    } finally {
      matcher.endPass();
      _visiting = false;
    }
  }

  void _prepare() {
    if (_indexStale) _rebuildIndex();
    if (colorSchemes.metaChanged(_rootNode())) {
      _shareCache.clear();
      final root = _rootNode();
      if (root != DocumentArena.noNode) arena.markDirty(root, DirtyFlags.style);
    }
    if (_chains case final chains? when chains.trie.length > _maxChains) {
      _forgetChains(chains);
    }
    while (_scopes.length < arena.length) {
      _scopes.add(null);
    }
    if (_unstyled.length < arena.length) {
      _unstyled = Uint8List(arena.length + 256)
        ..setRange(0, _unstyled.length, _unstyled);
    }
  }

  void _rebuildIndex() => _buildIndex(-1);

  /// An index being built a slice at a time; the one in place serves until
  /// it is done. See [_buildIndex].
  _IndexBuild? _building;

  /// Moves on every change to what the index is built from.
  var _sheetsVersion = 0;

  /// Moves on every change to the sheets in use, so a cache of what their
  /// rules styled can tell it is out of date.
  int get sheetsVersion => _sheetsVersion;

  /// Builds the rule index from the sheets in use, for at most
  /// [budgetMicros] when that is not negative, and returns whether it is
  /// done. A build stopped short goes on where it was at the next call,
  /// unless the sheets changed meanwhile: github.com's 20,000 rules took a
  /// frame of the view 20 ms to index each time a sheet moved.
  bool _buildIndex(int budgetMicros) {
    var build = _building;
    if (build == null || build.version != _sheetsVersion) {
      if (_sharedIndexFor(_authorSheets) case final shared?) {
        _building = null;
        _finishIndex(_borrowingShared(shared), shared: shared);
        _borrowReaches(shared);
        _borrowInvalidation(shared);
        return true;
      }
      build = _building = _startIndex();
    }
    if (!_fillIndex(build, budgetMicros)) return false;
    _building = null;
    _finishIndex(build);
    return true;
  }

  /// Rule indexes of engines let go of, by the parsed sheets they were
  /// built from, for the next engine over the same sheets: each edit of a
  /// previewed page loads it again, and filing github.com's 20,000 rules
  /// again took a fifth of the load. An engine reads one as it is and
  /// copies what it must change, as it does the user-agent index (see
  /// [RuleSet.borrowing]), so nothing changes one once kept.
  static final LinkedHashMap<_SharedIndexKey, _SharedIndex> _sharedIndexes =
      LinkedHashMap();

  /// Indexes kept at most, and the rules they may hold together.
  static const keptIndexes = 4;
  static const keptIndexRules = 60000;

  /// Rules filed into the kept indexes, for tests.
  static int get keptRules =>
      _sharedIndexes.values.fold(0, (sum, shared) => sum + shared.rules);

  /// Indexes taken from those kept, for tests and profiling.
  static int sharedIndexHits = 0;

  _SharedIndexKey? _sharedKeyOf(List<_AuthorSheet> sheets) =>
      switch (_sharesUserAgent && sheets.isNotEmpty) {
        true => _SharedIndexKey(_shared, _quirksMode, _optgroupAtom, [
          for (final scoped in sheets) (scoped.sheet, scoped.scope),
        ]),
        false => null,
      };

  _SharedIndex? _sharedIndexFor(List<_AuthorSheet> sheets) {
    final key = _sharedKeyOf(sheets);
    if (key == null) return null;
    final shared = _sharedIndexes.remove(key);
    if (shared == null) return null;
    _sharedIndexes[key] = shared;
    sharedIndexHits++;
    return shared;
  }

  /// The reaches worked out from the index being kept, for the engines
  /// that borrow it, or `null` when they were not worked out from it alone.
  ({EstimateRisk risk, RuleReach before, RuleReach after})? _lentReaches() {
    if (_reachesStale) return null;
    return (
      risk: EstimateRisk.lent(_riskReach),
      before: RuleReach.lent(_beforeBoxesReach),
      after: RuleReach.lent(_afterBoxesReach),
    );
  }

  /// Reads the reaches an engine let go of with [shared], instead of
  /// filing every rule again: ghreadme's reload spent a twentieth on it.
  void _borrowReaches(_SharedIndex shared) {
    final reaches = shared.reaches;
    if (reaches == null) return;
    _riskReach = EstimateRisk.borrowing(reaches.risk, matcher);
    _beforeBoxesReach = RuleReach.borrowing(reaches.before, matcher);
    _afterBoxesReach = RuleReach.borrowing(reaches.after, matcher);
    _reachesStale = false;
  }

  /// Reads the invalidation sets an engine let go of with [shared], unless
  /// this one read its own already: a page loaded again whose scripts
  /// change a class before its first frame read every rule into them,
  /// 6 ms of each reload of ghreadme.
  void _borrowInvalidation(_SharedIndex shared) {
    _borrowedIndex = shared;
    final kept = shared.invalidation;
    if (kept == null || _invalidatedRules != 0) return;
    _invalidation = kept.sets;
    _invalidationBorrowed = true;
    _invalidatedSheets
      ..clear()
      ..addAll(kept.sheets);
    _invalidatedScoped
      ..clear()
      ..addAll(kept.scoped);
    _invalidatedRules = kept.rules;
    _invalidatedQuirks = kept.quirks;
  }

  /// The invalidation sets this engine read, for the engines after it over
  /// the same sheets, or `null` when it read none.
  _KeptInvalidation? _lentInvalidation() {
    if (_invalidationStale || _invalidatedRules == 0) return null;
    _invalidationBorrowed = true;
    return _KeptInvalidation(
      _invalidation,
      {..._invalidatedSheets},
      {..._invalidatedScoped},
      _invalidatedRules,
      _invalidatedQuirks,
    );
  }

  /// A build reading [shared]'s sets as they are.
  _IndexBuild _borrowingShared(_SharedIndex shared) {
    final from = shared.build;
    final build = _borrowingBuild(from)
      ..siblings = from.siblings
      ..relational = from.relational
      ..relationalSiblings = from.relationalSiblings
      ..states = from.states;
    build.bases.addAll(from.bases);
    build.contexts.addAll(from.contexts);
    build.hasBases.addAll(from.hasBases);
    build.siblingBases.addAll(from.siblingBases);
    return build;
  }

  /// The build the index in use came from, and the rules it held then.
  _IndexBuild? _builtIndex;
  var _builtRules = 0;

  static int _rulesOf(_IndexBuild build) =>
      build.sets.fold(0, (sum, set) => sum + set.length);

  /// Lets go of what the engine holds for others: its rule index, unless a
  /// rule was filed into it since it was built, is kept for the next
  /// engine over the same sheets.
  void dispose() {
    // An index taken from those kept gets the sets this engine read, if
    // the one that kept it had read none.
    if (_borrowedIndex case final borrowed?
        when borrowed.invalidation == null) {
      borrowed.invalidation = _lentInvalidation();
    }
    _borrowedIndex = null;
    final build = _builtIndex;
    _builtIndex = null;
    if (build == null || _indexStale || _building != null) return;
    if (_rulesOf(build) != _builtRules) return;
    final key = _sharedKeyOf(_indexedSheets);
    if (key == null || _builtRules > keptIndexRules) return;
    for (final set in build.sets) {
      set.forgetCopier();
    }
    _sharedIndexes.remove(key);
    _sharedIndexes[key] =
        _SharedIndex(
            build,
            _builtRules,
            _chains?.footprint,
            _chains?.footprintAtoms ?? 0,
          )
          ..reaches = _lentReaches()
          ..invalidation = _lentInvalidation();
    while (_sharedIndexes.length > keptIndexes || keptRules > keptIndexRules) {
      _sharedIndexes.remove(_sharedIndexes.keys.first);
    }
  }

  _IndexBuild _startIndex() {
    // The user-agent rules are read where they were filed for every
    // document; the sets copy them only when an author rule is filed.
    final build = _borrowingBuild(_userAgentIndex())
      ..siblings = _userAgent.hasSiblingCombinators
      ..relational = _userAgent.hasRelational
      ..relationalSiblings = _userAgent.relationalLooksAtSiblings
      ..states = _userAgent.stateMask;
    build.contexts.addAll(_userAgent.contexts);
    build.hasBases.addAll(_userAgent.hasBases);
    build.siblingBases.addAll(_userAgent.siblingBases);
    final sheets = build.sheets;
    final rules = sheets.fold<int>(
      0,
      (sum, scoped) => sum + scoped.sheet.rules.length,
    );
    // The order numbers left are shared out between the gaps around the
    // sheets: github.com puts sheets of hundreds of rules among the others
    // as its views render, and each that found no room built the index
    // again, 13 to 50 ms, under a script's geometry read.
    final free = _maxOrder - _firstAuthorOrder - rules;
    final share = switch (free > 0) {
      true => free ~/ (sheets.length + 2),
      false => 0,
    };
    final room = switch (share < _roomAfterSheet) {
      true => share,
      false => _roomAfterSheet,
    };
    var base = _firstAuthorOrder + room;
    for (final scoped in sheets) {
      build.bases.add(base);
      base += scoped.sheet.rules.length + room;
    }
    return build;
  }

  /// Files the author rules of [build] into its sets, from where it
  /// stopped, until [budgetMicros] is used when that is not negative.
  bool _fillIndex(_IndexBuild build, int budgetMicros) {
    final clock = build.clock
      ..reset()
      ..start();
    final sheets = build.sheets;
    while (build.sheet < sheets.length) {
      final scoped = sheets[build.sheet];
      final sheet = scoped.sheet;
      if (build.rule == 0) {
        if (sheet.hasSiblingCombinators) build.siblings = true;
        if (sheet.hasRelational) build.relational = true;
        if (sheet.relationalLooksAtSiblings) build.relationalSiblings = true;
        build.contexts.addAll(sheet.contexts);
        build.hasBases.addAll(sheet.hasBases);
        build.siblingBases.addAll(sheet.siblingBases);
        build.states |= sheet.stateMask;
      }
      // The document's rules outrank a shadow tree's where both reach an
      // element, as `:host` and `::slotted()` rules do.
      final origin = switch (scoped.scope) {
        0 => 2,
        _ => 1,
      };
      final rules = sheet.rules;
      final base = build.bases[build.sheet];
      while (build.rule < rules.length) {
        build.add(rules[build.rule++], origin, scoped.scope, base);
        final checks = budgetMicros >= 0 && build.rule & 255 == 0;
        if (checks && clock.elapsedMicroseconds >= budgetMicros) return false;
      }
      build.sheet++;
      build.rule = 0;
    }
    return true;
  }

  ChainFootprint _footprintOf(List<RuleSet> sets, List<_AuthorSheet> sheets) {
    final key = switch (_sharesUserAgent && sharedAtoms) {
      true => _FootprintKey(
        _shared,
        arena.atoms,
        arena.atoms.length,
        _quirksMode,
        _optgroupAtom,
        [for (final scoped in sheets) (scoped.sheet, scoped.scope)],
      ),
      false => null,
    };
    if (key != null) {
      if (_Chains.footprints[key] case final known?) return known;
    }
    final footprint = ChainFootprint(arena.atoms.length);
    for (final set in sets) {
      for (final entry in set.stable.entries) {
        footprint.add(entry.rule.selector);
      }
    }
    footprint.predicates.freeze(arena.atoms.length);
    if (key == null) return footprint;
    final kept = _Chains.footprints;
    if (kept.length >= _Chains.keptFootprints) kept.remove(kept.keys.first);
    return kept[key] = footprint;
  }

  void _finishIndex(_IndexBuild build, {_SharedIndex? shared}) {
    final sheets = build.sheets;
    for (var at = 0; at < sheets.length; at++) {
      sheets[at].base = build.bases[at];
    }
    _invalidationStale = true;
    final index = build.index;
    final beforeIndex = build.beforeIndex;
    final afterIndex = build.afterIndex;
    final beforeContent = build.beforeContent;
    final afterContent = build.afterContent;
    final markerIndex = build.markerIndex;
    final backdropIndex = build.backdropIndex;
    final placeholderIndex = build.placeholderIndex;
    final selectionIndex = build.selectionIndex;
    final firstLetterIndex = build.firstLetterIndex;
    final firstLineIndex = build.firstLineIndex;
    final trackIndex = build.trackIndex;
    final thumbIndex = build.thumbIndex;
    final contexts = build.contexts;
    final hasBases = build.hasBases;
    final siblingBases = build.siblingBases;
    final siblings = build.siblings;
    final relational = build.relational;
    final relationalSiblings = build.relationalSiblings;
    final states = build.states;
    _usesCounters = _html?.reset() ?? false;
    index.applyEnvironment(_environment);
    beforeIndex.applyEnvironment(_environment);
    afterIndex.applyEnvironment(_environment);
    beforeContent.applyEnvironment(_environment);
    afterContent.applyEnvironment(_environment);
    backdropIndex.applyEnvironment(_environment);
    placeholderIndex.applyEnvironment(_environment);
    selectionIndex.applyEnvironment(_environment);
    firstLetterIndex.applyEnvironment(_environment);
    firstLineIndex.applyEnvironment(_environment);
    trackIndex.applyEnvironment(_environment);
    thumbIndex.applyEnvironment(_environment);
    _registerProperties();
    if (_chains case final chains?) {
      final footprint = switch (shared) {
        _SharedIndex(footprint: final known?, :final atoms)
            when atoms == arena.atoms.length =>
          known,
        _ => _footprintOf([
          index,
          beforeIndex,
          afterIndex,
          beforeContent,
          afterContent,
          markerIndex,
          backdropIndex,
          placeholderIndex,
          selectionIndex,
          firstLetterIndex,
          firstLineIndex,
          trackIndex,
          thumbIndex,
        ], sheets),
      };
      chains
        ..footprint = footprint
        ..footprintAtoms = arena.atoms.length
        ..signals.reset(footprint.predicates)
        ..ownAtomMask = footprint.ownAtoms
        ..ancestorAtomMask = footprint.ancestorAtoms
        ..trie.reset(chains.ownAtomMask, chains.ancestorAtomMask);
    }
    _builtIndex = build;
    _builtRules = _rulesOf(build);
    _index = index;
    _beforeIndex = beforeIndex;
    _afterIndex = afterIndex;
    _beforeContent = beforeContent;
    _afterContent = afterContent;
    _markerIndex = markerIndex;
    _backdropIndex = backdropIndex;
    _placeholderIndex = placeholderIndex;
    _selectionIndex = selectionIndex;
    _firstLetterIndex = firstLetterIndex;
    _firstLineIndex = firstLineIndex;
    _trackIndex = trackIndex;
    _thumbIndex = thumbIndex;
    _notePseudoSets();
    _hasSiblingCombinators = siblings;
    _html?.resetRelations(contexts, hasBases, siblingBases);
    arena.relationalInvalidation = switch ((relational, relationalSiblings)) {
      (false, _) => 0,
      (true, false) => 1,
      (true, true) => 2,
    };
    _stateMask = states;
    arena.controls.restylesAncestors = states & 8 != 0;
    _indexStale = false;
    _indexedSheets = List.of(_authorSheets);
    _indexedQuirks = _quirksMode;
    _epoch++;
    _reachesStale = true;
    // The styles shared across documents follow from the user-agent rules
    // alone, which every index of theirs files alike.
    _ownShares.clear();
    _scopeMemo.clear();
  }

  /// Takes the custom properties the author sheets register.
  void _registerProperties() {
    _registered.clear();
    _nonInheriting.clear();
    _syntaxes.clear();
    for (final scoped in _authorSheets) {
      for (final rule in scoped.sheet.propertyRules) {
        final atom = arena.atoms.intern(rule.name);
        _registered[atom] = rule.initialValue;
        if (!rule.inherits) _nonInheriting.add(atom);
        if (rule.syntax != '*') _syntaxes[atom] = rule.syntax;
      }
    }
  }

  void _forgetChains(_Chains chains) {
    _epoch++;
    chains
      ..trie.reset(chains.ownAtomMask, chains.ancestorAtomMask)
      ..signals.forgetSets();
    for (final set in [
      _index,
      _beforeIndex,
      _afterIndex,
      _beforeContent,
      _afterContent,
      _backdropIndex,
      _placeholderIndex,
      _selectionIndex,
      _firstLetterIndex,
      _firstLineIndex,
      _trackIndex,
      _thumbIndex,
    ]) {
      set.forgetChains();
    }
  }

  void _visit(
    int node,
    _Mode mode,
    int bloom,
    int parentStyleId,
    int parentChain,
  ) {
    final tag = arena.tagAtom[node];
    final flags = arena.dirtyFlags[node];
    if (_unstyledCount != 0 && _isUnstyled(node)) {
      // Styled when read; what was added below it waits with it.
      if (flags & _styleBits != 0) _html?.markUnstyled(node);
      return;
    }
    if (tag == Atoms.text) {
      arena.styleId[node] = parentStyleId;
      arena.dirtyFlags[node] = flags & ~_styleBits;
      return;
    }
    if (tag == Atoms.comment || tag == Atoms.doctype) {
      arena.dirtyFlags[node] = flags & ~_styleBits;
      return;
    }
    final isElement = tag != Atoms.document;
    final explicit = flags & DirtyFlags.style != 0;
    final selfOnly =
        flags & DirtyFlags.ownStyle != 0 ||
        (flags & DirtyFlags.selfStyle != 0 &&
            (_html?.siblingCandidates.mightMatch(node) ?? false)) ||
        (flags & DirtyFlags.relationStyle != 0 &&
            (_html?.hasCandidates.mightMatch(node) ?? false));
    if (!isElement) {
      final chain = switch (node) {
        0 => parentChain,
        _ => PathTrie.none,
      };
      _descend(node, mode, bloom, pool.initialId, chain);
      return;
    }
    final owed = switch (mode) {
      _Mode.none => false,
      _Mode.readers => _readsParent(node),
      _Mode.inherited || _Mode.all => true,
    };
    final needsStyle = owed || explicit || selfOnly;
    if (!needsStyle && flags & DirtyFlags.subtreeStyle == 0) return;
    // A sliced pass that ran out leaves this element and what follows it
    // flagged; the ancestors keep their subtree flag on the way out. An
    // element the pass owed a restyle to, through its parent, is flagged
    // for one of its own.
    if (needsStyle && _outOfSlice()) {
      if (owed && !explicit) {
        arena.dirtyFlags[node] = arena.dirtyFlags[node] | DirtyFlags.style;
      }
      return;
    }
    if (needsStyle &&
        (_html?.defer(node, mode, tag, bloom, parentChain) ?? false)) {
      return;
    }
    if (needsStyle) {
      _passStyled++;
      if (node >= _restyledIn.length) {
        _restyledIn = Int32List(arena.length + 256)
          ..setRange(0, _restyledIn.length, _restyledIn);
      }
      _restyledIn[node] = _pass;
      _restyles++;
    }
    final chain = _childChain(parentChain, node, bloom);

    var styleId = arena.styleId[node];
    var childMode = mode;
    if (needsStyle) {
      final oldId = styleId;
      final oldScope = _customScopeOf(node);
      final isFirst = !_everStyled.contains(node);
      styleId = _compute(node, parentStyleId, bloom, chain);
      arena.styleId[node] = styleId;
      _flagChange(node, oldId, styleId);
      if (onStyleChanged != null) {
        _everStyled.add(node);
        onStyleChanged?.call(node, oldId, styleId, isFirst);
      }
      _html?.syncBoxes(node, styleId, bloom, chain);
      final contextChanged =
          _html?.contextChanged(node, _bloomWords, bloom) ?? false;
      final reachesDown =
          explicit || contextChanged || _containerChanged(oldId, styleId);
      // Custom properties live outside the computed values, so a new scope
      // reaches the children as a changed inherited value does.
      // So does a box that starts or stops laying its children out as flex
      // or grid items, which are blockified.
      final passesOn =
          !identical(oldScope, _customScopeOf(node)) ||
          !_sameInherited(oldId, styleId) ||
          _itemsChanged(oldId, styleId);
      childMode = switch ((reachesDown, mode)) {
        (true, _) => _Mode.all,
        (_, _Mode.all) => _Mode.all,
        _ when passesOn => _Mode.inherited,
        _ when styleId != oldId => _Mode.readers,
        _ => _Mode.none,
      };
      if (explicit && _hasSiblingCombinators) _flagFollowingSiblings(node);
    }
    final syncsLetter = _html?.syncsFirstLetters ?? false;
    if (_leavesBelow(node, styleId)) {
      // What is below places and sizes nothing the read waits for: it
      // stays flagged, with what this element passes on, for the next
      // pass.
      arena.dirtyFlags[node] =
          (arena.dirtyFlags[node] & ~_styleBits) | DirtyFlags.subtreeStyle;
      if (childMode != _Mode.none) _flagRest(arena.flatFirstChild(node));
      // Its first letter is looked for when that pass goes below it.
      if (syncsLetter && needsStyle) {
        _letterBlocks.putIfAbsent(node, () => DocumentArena.noNode);
      }
      return;
    }
    arena.dirtyFlags[node] = arena.dirtyFlags[node] & ~_styleBits;

    final childBloom = _extendBloom(bloom, node);
    _descend(node, childMode, childBloom, styleId, _descent(chain));
    // The first letter may stand in any of the children, styled now; a
    // change below a block holding one looks for it again.
    if (syncsLetter && (needsStyle || _letterBlocks.containsKey(node))) {
      _html?.syncFirstLetter(node, styleId, bloom, chain);
    }
  }

  /// Whether a [restyleThrough] pass leaves the subtree of [node], styled
  /// [styleId], for a later pass: [node] lies before the element the pass
  /// stops after, outside it, and is not shown or is placed out of the
  /// flow, so nothing below it moves or sizes that element, whose own style
  /// follows only from its ancestors. github.com's reads restyled every
  /// menu and dialog before the box they read.
  bool _leavesBelow(int node, int styleId) {
    if (_stopChain.isEmpty || _stopChain.contains(node)) return false;
    if (_usesCounters || usesAnchors) return false;
    final style = pool[styleId];
    final hides = style.isDisplayNone || style.isOutOfFlow;
    return hides && !_flatInside(node, _stopAfter);
  }

  bool _flatInside(int node, int ancestor) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (cursor == ancestor) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  bool _itemsChanged(int oldId, int styleId) {
    if (oldId == styleId || oldId < 0) return false;
    return _holdsItems(pool[oldId]) != _holdsItems(pool[styleId]);
  }

  static bool _holdsItems(ComputedStyle style) => switch (style.display) {
    Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
    _ => false,
  };

  /// Leaves [node] unstyled when the first pass may, keeping the ancestor
  /// filter and chain of its parent for when it is read; returns whether
  /// it did.
  bool _defer(int node, _Mode mode, int tag, int bloom, int parentChain) {
    if (!_defers(mode, tag, node)) return false;
    final parent = arena.flatParent(node);
    if (parent != DocumentArena.noNode && !_frontiers.containsKey(parent)) {
      const words = AncestorBloom.words;
      _keepFrontier(
        parent,
        _Frontier(
          Int32List(words * 2)..setRange(0, words, _bloomWords, bloom),
          parentChain,
          _epoch,
          _pass,
          _restyles,
        ),
      );
    }
    _markUnstyled(node, makeBoxes: true);
    return true;
  }

  /// Whether the first pass leaves an element it reached unstyled: it has
  /// styled its budget, and nothing needs every element styled.
  bool _defers(_Mode mode, int tag, int node) =>
      styleOnDemand &&
      ((_firstPass && mode == _Mode.all) || node >= _parsedFrom) &&
      _passStyled >= onDemandBudget &&
      !_risk.everything &&
      !_beforeBoxes.everything &&
      !_afterBoxes.everything &&
      tag != Atoms.html &&
      tag != Atoms.body;

  /// Whether [node]'s ancestors in the flat tree are the ancestors its
  /// selectors see, so the chain of the flat tree describes it: not inside a
  /// shadow tree, and not assigned to a slot.
  /// The chain [node] stands on below the chain [parent], or none when the
  /// engine does not match by chain or [node] has no place on one.
  int _childChain(int parent, int node, int bloom) {
    final chains = _chains;
    if (chains == null || !_isOnChain(node)) return PathTrie.none;
    return chains.trie.child(parent, node, _bloomWords, bloom);
  }

  /// The chain below the element whose chain is [chain].
  int _descent(int chain) => _chains?.trie.descent(chain) ?? PathTrie.none;

  bool _isOnChain(int node) {
    if (arena.shadow.isEmpty) return true;
    if (arena.shadow.scopeOf(node) != 0) return false;
    return arena.flatParent(node) == arena.parentIdx[node];
  }

  void _descend(int node, _Mode mode, int bloom, int styleId, int chain) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final offChain =
          _chainOnly && arena.isElement(child) && !_stopChain.contains(child);
      if (offChain) {
        _leaveForLater(node, child, mode);
        child = arena.flatNextSibling(child);
        continue;
      }
      _visit(child, mode, bloom, styleId, chain);
      if (_stopChain.isNotEmpty && _stopChain.contains(child)) {
        _sliceInterrupted = true;
      }
      if (_sliceInterrupted) {
        arena.dirtyFlags[node] |= DirtyFlags.subtreeStyle;
        // The siblings not reached yet owe what the pass carried to them.
        if (mode != _Mode.none) _flagRest(arena.flatNextSibling(child));
        return;
      }
      child = arena.flatNextSibling(child);
    }
  }

  /// Leaves [child] of [node] to a later pass, owing it what the pass
  /// carried to it, with [node] flagged so that pass looks below it.
  void _leaveForLater(int node, int child, _Mode mode) {
    if (mode != _Mode.none) arena.dirtyFlags[child] |= DirtyFlags.style;
    if (arena.dirtyFlags[child] & _styleBits != 0) {
      arena.dirtyFlags[node] |= DirtyFlags.subtreeStyle;
    }
  }

  /// Flags [first] and the siblings after it for a restyle of their own,
  /// for a sliced pass that stopped before it reached them.
  void _flagRest(int first) {
    var sibling = first;
    while (sibling != DocumentArena.noNode) {
      arena.dirtyFlags[sibling] |= DirtyFlags.style;
      sibling = arena.flatNextSibling(sibling);
    }
  }

  /// The ancestor filter for the children of [node], as the offset of its
  /// words in [_bloomWords]: the filter at [parent] plus [node]'s own tag,
  /// id and classes.
  int _extendBloom(int parent, int node) {
    const words = AncestorBloom.words;
    final base = parent + words;
    if (base + words > _bloomWords.length) {
      final grown = Int32List(_bloomWords.length * 2)
        ..setRange(0, _bloomWords.length, _bloomWords);
      _bloomWords = grown;
    }
    final filter = _bloomWords
      ..setRange(base, base + words, _bloomWords, parent);
    void set(int atom) {
      final slot = AncestorBloom.slot(atom);
      filter[base + (slot >> 5)] |= 1 << (slot & 31);
    }

    set(arena.tagAtom[node]);
    final idAtom = arena.idAtom[node];
    if (idAtom != 0) set(idAtom);
    final classEnd = arena.classStart[node] + arena.classCount[node];
    for (var index = arena.classStart[node]; index < classEnd; index++) {
      set(arena.classPool[index]);
    }
    return base;
  }

  /// Whether every bit of [slots] is set in the filter at [bloom].
  bool _ancestorsMayMatch(List<int> slots, int bloom) {
    final filter = _bloomWords;
    for (final slot in slots) {
      if (filter[bloom + (slot >> 5)] & (1 << (slot & 31)) == 0) return false;
    }
    return true;
  }

  /// Flags the siblings after [node]: just themselves, or their whole
  /// subtrees when a dependency cannot be tracked per element.
  void _flagFollowingSiblings(int node) {
    const bit = DirtyFlags.selfStyle;
    var sibling = arena.nextSiblingIdx[node];
    while (sibling != DocumentArena.noNode) {
      arena.dirtyFlags[sibling] |= bit;
      sibling = arena.nextSiblingIdx[sibling];
    }
  }

  /// Whether styles [oldId] and [newId] agree on every inherited property,
  /// so children that inherit from the element keep their style.
  bool _sameInherited(int oldId, int newId) {
    if (oldId == newId) return true;
    final before = pool[oldId];
    final after = pool[newId];
    for (final prop in _inheritedProps) {
      if (before.kindOf(prop) != after.kindOf(prop) ||
          before.numberOf(prop) != after.numberOf(prop) ||
          before.pxOf(prop) != after.pxOf(prop)) {
        return false;
      }
    }
    return true;
  }

  /// Per node, whether its style took a value of its parent's with
  /// `inherit` for a property that does not inherit.
  var _parentReaders = Uint8List(0);

  bool _readsParent(int node) =>
      node < _parentReaders.length && _parentReaders[node] != 0;

  void _noteReadsParent(int node, bool reads) {
    if (node >= _parentReaders.length) {
      if (!reads) return;
      final grown = Uint8List(arena.length + 64)
        ..setRange(0, _parentReaders.length, _parentReaders);
      _parentReaders = grown;
    }
    _parentReaders[node] = switch (reads) {
      true => 1,
      false => 0,
    };
  }

  /// Whether the style being computed took a value with `inherit` for a
  /// property that does not inherit.
  var _tookFromParent = false;

  /// Whether an element became or stopped being a query container, or was
  /// renamed: what the `@container` rules below it see changed.
  bool _containerChanged(int oldId, int newId) {
    if (oldId == newId || (_html?.containers.isEmpty ?? true)) return false;
    final before = pool[oldId];
    final after = pool[newId];
    return before.numberOf(Prop.containerType) !=
            after.numberOf(Prop.containerType) ||
        before.numberOf(Prop.containerName) !=
            after.numberOf(Prop.containerName);
  }

  var _invalidation = InvalidationSets();

  /// Whether [_invalidation] is one an engine let go of, kept with the
  /// rule index this one took, which it copies before it changes it.
  var _invalidationBorrowed = false;

  /// The kept index this engine took, see [_buildIndex].
  _SharedIndex? _borrowedIndex;

  /// Whether [_invalidation] waits to be read from the rules in use, which
  /// happens on the first change it is asked about: most pages are styled
  /// many times before a script changes anything.
  var _invalidationStale = true;

  /// The sheets whose rules [_invalidation] holds, by whether they were
  /// read as a shadow tree's. A sheet that leaves keeps its names there:
  /// the sets only ever reach too far, never too short, so a page adding a
  /// sheet reads that sheet's rules and not every rule again.
  final Set<StyleSheet> _invalidatedSheets = {};
  final Set<StyleSheet> _invalidatedScoped = {};

  /// Rules in [_invalidation], and whether the quirks sheet's are.
  var _invalidatedRules = 0;
  var _invalidatedQuirks = false;

  /// Rules read into the invalidation sets so far, for tests and profiling.
  int invalidationRulesRead = 0;

  void _buildInvalidation() {
    _invalidationStale = false;
    var present = _userAgent.rules.length;
    for (final scoped in _authorSheets) {
      present += scoped.sheet.rules.length;
    }
    // Names of sheets that left only cost restyles they did not need;
    // once they are most of the sets, the sets are read again.
    final fresh =
        _invalidatedRules == 0 ||
        _invalidatedRules > present * 2 ||
        (_invalidatedQuirks && !_quirksMode);
    if (fresh) {
      _invalidation = switch (_invalidationBorrowed) {
        true => InvalidationSets(),
        false => _invalidation..clear(),
      };
      _invalidationBorrowed = false;
      _invalidatedSheets.clear();
      _invalidatedScoped.clear();
      _invalidatedRules = 0;
      _invalidatedQuirks = false;
      _invalidateRules(_userAgent.rules, scoped: false);
    }
    if (_quirksMode && !_invalidatedQuirks) {
      _invalidatedQuirks = true;
      _invalidateRules(_quirks.rules, scoped: false);
    }
    for (final scoped in _authorSheets) {
      final inShadow = scoped.scope != 0;
      final seen = switch (inShadow) {
        true => _invalidatedScoped,
        false => _invalidatedSheets,
      };
      if (!seen.add(scoped.sheet)) continue;
      _invalidateRules(scoped.sheet.rules, scoped: inShadow);
    }
  }

  void _invalidateRules(List<StyleRule> rules, {required bool scoped}) {
    if (_invalidationBorrowed) {
      _invalidation = _invalidation.copy();
      _invalidationBorrowed = false;
    }
    for (final rule in rules) {
      _invalidation.addRule(rule, scoped: scoped);
    }
    _invalidatedRules += rules.length;
    invalidationRulesRead += rules.length;
  }

  final InvalidationSubjects _reached = InvalidationSubjects();

  @override
  bool attributeChanged(
    int node,
    int name,
    Int32List oldClasses,
    int oldClassCount,
    int oldId,
  ) {
    if (_indexStale || !arena.isElement(node)) return false;
    if (_invalidationStale) _buildInvalidation();
    _reached.clear();
    var use = InvalidationSets.self;
    switch (name) {
      case Atoms.classAttr:
        use |= _classesChanged(node, oldClasses, oldClassCount);
      case Atoms.idAttr:
        final newId = arena.idAtom[node];
        if (newId == oldId) return true;
        if (oldId != 0) use |= _invalidation.ofId(oldId, _reached);
        if (newId != 0) use |= _invalidation.ofId(newId, _reached);
        use |= _invalidation.ofAttribute(name, _reached);
      default:
        use |= _invalidation.ofAttribute(name, _reached);
    }
    if (use & InvalidationSets.everything != 0) return false;
    _flagReach(node, use);
    return true;
  }

  /// Flags what a change to the interaction [state] of [node], a
  /// [StateFlags] bit, can restyle: [node] alone when only rules about it
  /// read the state, the elements below, after or above it that rules read
  /// it of as well, or nothing when no rule reads it. Pressing a button
  /// changes `:active` on every element up to the root, and restyling each
  /// one's subtree restyled the whole page.
  void stateChanged(int node, int state) {
    if (!arena.isElement(node)) return;
    if (_indexStale) {
      arena.markDirty(node, DirtyFlags.style);
      return;
    }
    if (_invalidationStale) _buildInvalidation();
    _reached.clear();
    final use = _invalidation.ofState(state, _reached);
    if (use == 0) return;
    if (use & InvalidationSets.everything != 0) {
      arena.markDirty(node, DirtyFlags.style);
      return;
    }
    _flagReach(node, use);
  }

  /// Flags [node] and what [use], with the subjects in [_reached], says a
  /// change to it reaches.
  void _flagReach(int node, int use) {
    arena.markDirty(node, DirtyFlags.ownStyle);
    if (use & InvalidationSets.relational != 0) arena.flagRelational(node);
    if (use & InvalidationSets.siblings != 0) {
      var sibling = arena.nextSiblingIdx[node];
      while (sibling != DocumentArena.noNode) {
        if (arena.isElement(sibling)) {
          arena.markDirty(sibling, DirtyFlags.selfStyle);
        }
        sibling = arena.nextSiblingIdx[sibling];
      }
    }
    if (use & InvalidationSets.descendants == 0) return;
    if (_reached.any) {
      arena.markDirty(node, DirtyFlags.style);
      return;
    }
    _flagReached(node);
  }

  /// The reach of the classes [node] gained or lost, the subjects below it
  /// gathered into [_reached].
  int _classesChanged(int node, Int32List oldClasses, int oldClassCount) {
    var use = 0;
    var changed = false;
    final start = arena.classStart[node];
    final end = start + arena.classCount[node];
    for (var at = start; at < end; at++) {
      final atom = arena.classPool[at];
      var had = false;
      for (var old = 0; old < oldClassCount && !had; old++) {
        had = oldClasses[old] == atom;
      }
      if (had) continue;
      changed = true;
      use |= _invalidation.ofClass(atom, _reached);
    }
    for (var old = 0; old < oldClassCount; old++) {
      final atom = oldClasses[old];
      if (arena.hasClass(node, atom)) continue;
      changed = true;
      use |= _invalidation.ofClass(atom, _reached);
    }
    if (!changed) return 0;
    return use | _invalidation.ofAttribute(Atoms.classAttr, _reached);
  }

  /// Flags the elements below [node], in the tree styles walk, that carry a
  /// name of [_reached].
  void _flagReached(int node) {
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        if (_reached.names(arena, child)) {
          arena.markDirty(child, DirtyFlags.ownStyle);
        }
        _flagReached(child);
      }
      child = arena.flatNextSibling(child);
    }
  }

  static const int _styleBits =
      DirtyFlags.ownStyle |
      DirtyFlags.style |
      DirtyFlags.subtreeStyle |
      DirtyFlags.selfStyle |
      DirtyFlags.relationStyle;

  void _flagChange(int node, int oldId, int newId) {
    if (oldId == newId) return;
    onRestyle?.call(node, oldId, newId);
    final oldLayout = pool[oldId].layoutKey;
    final newLayout = pool[newId].layoutKey;
    if (oldLayout != newLayout) {
      arena.markDirty(node, DirtyFlags.layout | DirtyFlags.paint);
      return;
    }
    arena.markDirty(node, DirtyFlags.paint);
  }

  /// Keeps the generated `::before` and `::after` boxes of [element] in step
  /// with the rules that match it now.
  void _syncPseudo(
    int element,
    int styleId,
    int bloom,
    int chain, {
    bool mayCreate = true,
  }) {
    final tag = arena.tagAtom[element];
    final hasBox =
        !(tag == Atoms.img ||
            tag == Atoms.br ||
            tag == Atoms.hr ||
            tag == Atoms.input ||
            tag == Atoms.textarea ||
            tag == Atoms.select ||
            tag == Atoms.iframe ||
            tag == Atoms.video ||
            tag == Atoms.audio ||
            tag == Atoms.canvas ||
            tag == Atoms.svg);
    for (final kind in const [PseudoElement.before, PseudoElement.after]) {
      final before = kind == PseudoElement.before;
      final index = switch (before) {
        true => _beforeIndex,
        false => _afterIndex,
      };
      final contentRules = switch (before) {
        true => _beforeContent,
        false => _afterContent,
      };
      // Nothing can give the element a box and it has none to drop.
      if (arena.pseudoNodes.isEmpty && contentRules.knownEmpty(chain)) continue;
      var box = arena.pseudoOf(element, before: before);
      // A `::first-letter` box in the slot is kept up apart.
      final holdsLetter = before && _firstLetters[element] == box;
      if (index.length == 0 || !hasBox) {
        if (box != DocumentArena.noNode && !holdsLetter) {
          _dropPseudo(element, before);
        }
        continue;
      }
      // Rules that only size or colour a box leave it without `content`.
      var hasContent = false;
      if (!contentRules.knownEmpty(chain)) {
        _gather(element, bloom, chain, pseudoKind: kind, contentOnly: true);
        hasContent = _matchBlocks.isNotEmpty;
      }
      if (!hasContent) {
        if (box != DocumentArena.noNode && !holdsLetter) {
          _dropPseudo(element, before);
        }
        continue;
      }
      // A `::before` with content takes the slot, and the first letter is
      // left in its text.
      if (holdsLetter) {
        _firstLetters.remove(element);
        if (_firstLetterTexts.remove(element) case final text?) {
          arena.textCuts.remove(text);
        }
      }
      final fresh = box == DocumentArena.noNode;
      if (fresh && !mayCreate) {
        _heldBoxes.add(element);
        continue;
      }
      _gather(element, bloom, chain, pseudoKind: kind);
      if (fresh) box = arena.createPseudo(element, before: before, text: '');
      final oldId = switch (fresh) {
        true => pool.initialId,
        false => arena.styleId[box],
      };
      final newId = _compute(
        box,
        styleId,
        bloom,
        chain,
        pseudoKind: kind,
        gathered: true,
      );
      final text = _generatedText(element, pool[newId], before: before);
      if (text == null) {
        switch (fresh) {
          case true:
            arena.setPseudo(
              element,
              before: before,
              pseudo: DocumentArena.noNode,
            );
          case false:
            _dropPseudo(element, before);
        }
        continue;
      }
      _settleBox(box);
      arena.styleId[box] = newId;
      final content = arena.firstChildIdx[box];
      arena.styleId[content] = newId;
      if (arena.textOverrides[content] != text) {
        arena.textOverrides[content] = text;
        arena.markDirty(box, DirtyFlags.layout | DirtyFlags.paint);
      }
      arena.dirtyFlags[box] &= ~_styleBits;
      _flagChange(box, oldId, newId);
      if (fresh) {
        arena.markDirty(element, DirtyFlags.layout | DirtyFlags.paint);
      }
    }
  }

  /// The `::marker` style of the list item [element] and the text its
  /// `content` gives the marker (`''` for `none`, `null` for `normal`), or
  /// `null` when no `::marker` rule reaches it.
  ({ComputedStyle style, int styleId, String? content})? markerOf(int element) {
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final box = _markers[element];
    if (box == null) return null;
    final styleId = arena.styleId[box];
    return (
      style: pool[styleId],
      styleId: styleId,
      content: _markerContents[element],
    );
  }

  /// Keeps the `::marker` style of [element] in step with the rules that
  /// match it now. The style lives on a detached box only the engine knows.
  void _syncMarker(int element, int styleId, int bloom, int chain) {
    final isListItem = pool[styleId].display == Kw.listItem;
    if (isListItem) {
      _gather(element, bloom, chain, pseudoKind: PseudoElement.marker);
    }
    if (!isListItem || _matchBlocks.isEmpty) {
      if (_markers.remove(element) != null) {
        _markerContents.remove(element);
        arena.markDirty(element, DirtyFlags.paint);
      }
      return;
    }
    final known = _markers[element];
    final box = known ?? arena.createElement(_markerAtom);
    _markers[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    // Linked up only while it is computed, so it reads the item's custom
    // properties without showing up as one of the item's nodes.
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: PseudoElement.marker,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    final content = _markerContent(element, pool[newId]);
    final changed =
        oldId != newId || _markerContents[element] != content || known == null;
    _markerContents[element] = content;
    if (changed) arena.markDirty(element, DirtyFlags.paint);
  }

  /// Whether an element can have a backdrop to style: only elements of the
  /// top layer do, so a page without any pays nothing.
  bool get _hasBackdrops => arena.topLayer.isNotEmpty || _backdrops.isNotEmpty;

  /// The style of the `::backdrop` of [element], or `null` when it is not in
  /// the top layer.
  ({ComputedStyle style, int styleId})? backdropOf(int element) {
    if (_backdrops.isEmpty) return null;
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final box = _backdrops[element];
    if (box == null) return null;
    final styleId = arena.styleId[box];
    return (style: pool[styleId], styleId: styleId);
  }

  /// The box [element]'s `::backdrop` style lives on, or `-1` when it has
  /// none.
  int backdropBoxOf(int element) => _backdrops[element] ?? DocumentArena.noNode;

  /// Keeps the `::backdrop` style of [element] in step with the rules that
  /// match it now, on a detached box as a marker's is.
  void _syncBackdrop(int element, int styleId, int bloom, int chain) {
    final inLayer = arena.topLayer.contains(element);
    if (inLayer) {
      _gather(element, bloom, chain, pseudoKind: PseudoElement.backdrop);
    }
    if (!inLayer || _backdropIndex.length == 0) {
      if (_backdrops.remove(element) != null) {
        arena.markDirty(element, DirtyFlags.paint);
      }
      return;
    }
    final known = _backdrops[element];
    final box = known ?? arena.createElement(_backdropAtom);
    _backdrops[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: PseudoElement.backdrop,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    if (oldId != newId || known == null) {
      arena.markDirty(element, DirtyFlags.paint);
    }
  }

  /// The style of the placeholder of the text field [element], or `null`
  /// when it is not one.
  ({ComputedStyle style, int styleId})? placeholderOf(int element) {
    if (_placeholders.isEmpty) return null;
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final box = _placeholders[element];
    if (box == null) return null;
    final styleId = arena.styleId[box];
    return (style: pool[styleId], styleId: styleId);
  }

  /// The style the selected text of [element] is drawn in, or `null`
  /// when no `::selection` rule matches it.
  ComputedStyle? selectionOf(int element) {
    if (_selections.isEmpty) return null;
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final box = _selections[element];
    if (box == null) return null;
    return pool[arena.styleId[box]];
  }

  /// Keeps the `::selection` style of [element] in step with the rules that
  /// match it now, on a detached box as a placeholder's is. Only an element
  /// with text of its own has one.
  void _syncSelection(int element, int styleId, int bloom, int chain) {
    var holdsText = false;
    var child = arena.firstChildIdx[element];
    while (child != DocumentArena.noNode && !holdsText) {
      holdsText = arena.tagAtom[child] == Atoms.text;
      child = arena.nextSiblingIdx[child];
    }
    if (holdsText) {
      _gather(element, bloom, chain, pseudoKind: PseudoElement.selection);
    }
    if (!holdsText || _matchBlocks.isEmpty) {
      if (_selections.remove(element) != null) {
        arena.markDirty(element, DirtyFlags.paint);
      }
      return;
    }
    final known = _selections[element];
    final box = known ?? arena.createElement(_selectionAtom);
    _selections[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: PseudoElement.selection,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    if (oldId != newId || known == null) {
      arena.markDirty(element, DirtyFlags.paint);
    }
  }

  final Map<int, int> _firstLines = {};
  late final int _firstLineAtom = arena.atoms.intern('::first-line');

  /// The style of the first formatted line of [element], or `null` when no
  /// `::first-line` rule matches it.
  ComputedStyle? firstLineOf(int element) {
    if (!hasFirstLines) return null;
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final box = _firstLines[element];
    if (box == null) return null;
    return pool[arena.styleId[box]];
  }

  /// The detached box that holds the `::first-line` style of [element], or
  /// [DocumentArena.noNode] when no rule matches it.
  int firstLineBoxOf(int element) =>
      _firstLines[element] ?? DocumentArena.noNode;

  /// Whether a `::first-line` rule may match an element.
  bool get hasFirstLines => _hasFirstLines || _firstLines.isNotEmpty;

  /// Keeps the `::first-line` style of [element] in step with the rules
  /// that match it now, on a detached box as a `::selection` style is.
  void _syncFirstLine(int element, int styleId, int bloom, int chain) {
    _gather(element, bloom, chain, pseudoKind: PseudoElement.firstLine);
    if (_matchBlocks.isEmpty) {
      if (_firstLines.remove(element) != null) {
        arena.markDirty(element, DirtyFlags.layout);
      }
      return;
    }
    final known = _firstLines[element];
    final box = known ?? arena.createElement(_firstLineAtom);
    _firstLines[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: PseudoElement.firstLine,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    if (oldId != newId || known == null) {
      arena.markDirty(element, DirtyFlags.layout);
    }
  }

  /// The `::first-letter` boxes, by their element: generated boxes in the
  /// element's `::before` slot that hold its first letter, which the text
  /// node they come from no longer shows (see [DocumentArena.textCuts]).
  final Map<int, int> _firstLetters = {};

  /// The text node whose first letter the `::first-letter` box of
  /// [element] holds, by element.
  final Map<int, int> _firstLetterTexts = {};

  /// Whether [box] is the `::first-letter` box of its element.
  bool isFirstLetterBox(int box) {
    if (_firstLetters.isEmpty || box == DocumentArena.noNode) return false;
    return _firstLetters[arena.parentIdx[box]] == box;
  }

  /// The blocks whose `::first-letter` rules matched when they were last
  /// synced, with the element holding their letter
  /// ([DocumentArena.noNode] while they hold none), so a change below one
  /// looks for its letter again.
  final Map<int, int> _letterBlocks = {};

  /// The block whose letter the `::first-letter` box of each holder shows,
  /// by holder.
  final Map<int, int> _letterOwners = {};

  bool get _syncsFirstLetters => _hasFirstLetters || _letterBlocks.isNotEmpty;

  /// Keeps the `::first-letter` box of the block [element] in step with the
  /// rules that match it and the text it starts with, after its children
  /// are styled. Only a block container has one, and only when its first
  /// content is a letter (see [_letterIn]): that letter, the punctuation
  /// around it and the white space before them are taken from their text
  /// into a box in the `::before` slot of the element holding the text,
  /// which the box inherits from.
  void _syncFirstLetter(int element, int styleId, int bloom, int chain) {
    if (!_holdsFirstLetter(pool[styleId])) {
      _dropLetterBlock(element);
      return;
    }
    _gather(element, bloom, chain, pseudoKind: PseudoElement.firstLetter);
    if (_matchBlocks.isEmpty) {
      _dropLetterBlock(element);
      return;
    }
    const words = AncestorBloom.words;
    final ownWords = Int32List(words)..setRange(0, words, _bloomWords, bloom);
    final epoch = _epoch;
    _letterWalkStyled = false;
    _letterFound = null;
    final own = arena.pseudoOf(element, before: true);
    final open = own == DocumentArena.noNode || own == _firstLetters[element];
    final found = switch (open && _letterIn(element) == 1) {
      true => _letterFound,
      false => null,
    };
    if (_letterWalkStyled) {
      // Styling below ran a cascade of its own: the block's rules are
      // gathered again, from its filter words put back.
      if (_epoch != epoch) {
        // The chains were forgotten meanwhile: the block's is stale.
        arena.markDirty(element, DirtyFlags.style);
        return;
      }
      _bloomWords.setRange(bloom, bloom + words, ownWords);
      _gather(element, bloom, chain, pseudoKind: PseudoElement.firstLetter);
    }
    final holder = switch (found) {
      null => DocumentArena.noNode,
      _ => found.holder,
    };
    final owner = _letterOwners[holder];
    if (owner != null && owner != element) {
      switch (_isAncestor(element, owner)) {
        // A block nearer the text has it.
        case true:
          _releaseLetter(element);
          _letterBlocks[element] = DocumentArena.noNode;
          return;
        case false:
          _releaseLetter(owner);
      }
    }
    if (found == null) {
      _releaseLetter(element);
      _letterBlocks[element] = DocumentArena.noNode;
      return;
    }
    final (holder: _, :text, :letters, :cut) = found;
    if (_letterBlocks[element] case final previous? when previous != holder) {
      _releaseLetter(element);
    }
    _letterBlocks[element] = holder;
    _letterOwners[holder] = element;
    final known = _firstLetters[holder];
    final fresh = known == null;
    final box =
        known ?? arena.createPseudo(holder, before: true, text: letters);
    _firstLetters[holder] = box;
    final oldId = switch (fresh) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    final newId = _compute(
      box,
      arena.styleId[holder],
      bloom,
      chain,
      pseudoKind: PseudoElement.firstLetter,
      gathered: true,
    );
    _settleBox(box);
    arena.styleId[box] = newId;
    final content = arena.firstChildIdx[box];
    arena.styleId[content] = newId;
    final previousText = _firstLetterTexts[holder];
    final changed =
        arena.textOverrides[content] != letters ||
        previousText != text ||
        arena.textCuts[text] != cut;
    if (changed) {
      if (previousText != null) arena.textCuts.remove(previousText);
      arena.textOverrides[content] = letters;
      arena.textCuts[text] = cut;
      _firstLetterTexts[holder] = text;
      arena.markDirty(holder, DirtyFlags.layout | DirtyFlags.paint);
    }
    arena.dirtyFlags[box] &= ~_styleBits;
    _flagChange(box, oldId, newId);
    if (fresh) arena.markDirty(holder, DirtyFlags.layout | DirtyFlags.paint);
  }

  /// Forgets that [block] has `::first-letter` rules, giving back its
  /// letter.
  void _dropLetterBlock(int block) {
    if (_letterBlocks.isEmpty) return;
    _releaseLetter(block);
    _letterBlocks.remove(block);
  }

  /// Gives the letter of [block] back to its text: the cut goes, and the
  /// box with it when it still stands in its holder's slot (a `::before`
  /// with content may have taken the slot over).
  void _releaseLetter(int block) {
    final holder = _letterBlocks[block];
    if (holder == null || holder == DocumentArena.noNode) return;
    _letterBlocks[block] = DocumentArena.noNode;
    if (_letterOwners[holder] != block) return;
    _letterOwners.remove(holder);
    final box = _firstLetters.remove(holder);
    if (_firstLetterTexts.remove(holder) case final text?) {
      arena.textCuts.remove(text);
    }
    if (box != null && arena.pseudoOf(holder, before: true) == box) {
      _dropPseudo(holder, true);
    }
    arena.markDirty(holder, DirtyFlags.layout | DirtyFlags.paint);
  }

  /// Whether [ancestor] stands above [node].
  bool _isAncestor(int ancestor, int node) {
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (cursor == ancestor) return true;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  /// What [_letterIn] found: the element holding the text, the text node,
  /// its first letter with the punctuation around it, and how many code
  /// units of the node that takes, white space before it included.
  ({int holder, int text, String letters, int cut})? _letterFound;

  /// Whether the search for a first letter styled an element that waited.
  var _letterWalkStyled = false;

  /// Looks for the first letter among the children of [parent] as Chrome
  /// does: `1` found (in [_letterFound]), `0` nothing shows there (the
  /// search goes on after [parent]), `-1` the first content is no letter.
  /// Comments, collapsible white space and children that show nothing in
  /// the line (not displayed, floated, positioned out of the flow, empty
  /// inline elements) are passed over; inline elements and the first
  /// in-flow block are looked into; anything else ends the search.
  int _letterIn(int parent) {
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.text) {
        final raw = arena.textOf(child);
        if (FirstLetter.of(raw) case final found?) {
          _letterFound = (
            holder: parent,
            text: child,
            letters: found.letters,
            cut: found.end,
          );
          return 1;
        }
        if (raw.trim().isNotEmpty) return -1;
      } else if (arena.isElement(child)) {
        final step = _letterInElement(child);
        if (step != 0) return step;
      }
      child = arena.nextSiblingIdx[child];
    }
    return 0;
  }

  /// [_letterIn] for the child element [element].
  int _letterInElement(int element) {
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
      _letterWalkStyled = true;
    }
    final style = pool[arena.styleId[element]];
    if (style.isDisplayNone || style.isOutOfFlow || style.isFloat) return 0;
    if (_isAtomicTag(arena.tagAtom[element])) return -1;
    final inline = switch (style.display) {
      Kw.inline || Kw.contents => true,
      Kw.block || Kw.listItem => false,
      _ => null,
    };
    if (inline == null) return -1;
    // Chrome takes the letter from the generated text: not done.
    final before = arena.pseudoOf(element, before: true);
    if (before != DocumentArena.noNode && before != _firstLetters[element]) {
      return -1;
    }
    final step = _letterIn(element);
    // A block holding no letter ends the search.
    if (step == 0 && !inline) return -1;
    return step;
  }

  /// Whether elements named [tag] are a line break or replaced, which end
  /// the search for a first letter.
  static bool _isAtomicTag(int tag) =>
      tag == Atoms.br ||
      tag == Atoms.img ||
      tag == Atoms.hr ||
      tag == Atoms.input ||
      tag == Atoms.textarea ||
      tag == Atoms.select ||
      tag == Atoms.iframe ||
      tag == Atoms.video ||
      tag == Atoms.audio ||
      tag == Atoms.canvas ||
      tag == Atoms.svg ||
      tag == Atoms.embed;

  /// Whether a box of [style] is a block container, which alone has a first
  /// letter.
  static bool _holdsFirstLetter(ComputedStyle style) => switch (style.display) {
    Kw.block ||
    Kw.listItem ||
    Kw.inlineBlock ||
    Kw.flowRoot ||
    Kw.tableCell => true,
    _ => false,
  };

  /// The box [element]'s placeholder style lives on, or `-1` when it has
  /// none.
  int placeholderBoxOf(int element) =>
      _placeholders[element] ?? DocumentArena.noNode;

  /// Keeps the placeholder style of the text field [element] in step with
  /// the rules that match it now, on a detached box as a marker's is.
  void _syncPlaceholder(int element, int styleId, int bloom, int chain) {
    final tag = arena.tagAtom[element];
    // A field has a placeholder to style only while it names one.
    final isField =
        (tag == Atoms.input || tag == Atoms.textarea) &&
        arena.hasAttribute(element, Atoms.placeholder);
    if (isField) {
      _gather(element, bloom, chain, pseudoKind: PseudoElement.placeholder);
    }
    if (!isField || _matchBlocks.isEmpty) {
      if (_placeholders.isNotEmpty && _placeholders.remove(element) != null) {
        arena.markDirty(element, DirtyFlags.paint);
      }
      return;
    }
    final known = _placeholders[element];
    final box = known ?? arena.createElement(_placeholderAtom);
    _placeholders[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: PseudoElement.placeholder,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    if (oldId != newId || known == null) {
      arena.markDirty(element, DirtyFlags.paint);
    }
  }

  /// The styles of the track and the thumb of the range input [element],
  /// or `null` when it is not one.
  ({ComputedStyle track, ComputedStyle thumb})? sliderPartsOf(int element) {
    if (_tracks.isEmpty) return null;
    if (_unstyledCount != 0 && _isUnstyled(element)) {
      _html?.styleOnDemand(element);
    }
    final track = _tracks[element];
    final thumb = _thumbs[element];
    if (track == null || thumb == null) return null;
    return (
      track: pool[arena.styleId[track]],
      thumb: pool[arena.styleId[thumb]],
    );
  }

  /// Keeps the styles of the track and the thumb of the range input
  /// [element] in step with the rules that match it now, each on a
  /// detached box as a placeholder's is: they size the input.
  void _syncSliderParts(int element, int styleId, int bloom, int chain) {
    final isRange =
        arena.tagAtom[element] == Atoms.input &&
        (arena.attribute(element, Atoms.typeAttr) ?? '').toLowerCase() ==
            'range';
    if (!isRange) {
      final hadTrack = _tracks.isNotEmpty && _tracks.remove(element) != null;
      final hadThumb = _thumbs.isNotEmpty && _thumbs.remove(element) != null;
      if (hadTrack || hadThumb) {
        arena.markDirty(element, DirtyFlags.layout | DirtyFlags.paint);
      }
      return;
    }
    final track = _syncSliderPart(
      element,
      styleId,
      bloom,
      chain,
      _tracks,
      _trackAtom,
      PseudoElement.sliderTrack,
    );
    final thumb = _syncSliderPart(
      element,
      styleId,
      bloom,
      chain,
      _thumbs,
      _thumbAtom,
      PseudoElement.sliderThumb,
    );
    if (track || thumb) {
      arena.markDirty(element, DirtyFlags.layout | DirtyFlags.paint);
    }
  }

  /// Styles one part of the range input [element] on its box in [boxes];
  /// whether its style changed.
  bool _syncSliderPart(
    int element,
    int styleId,
    int bloom,
    int chain,
    Map<int, int> boxes,
    int atom,
    int pseudoKind,
  ) {
    _gather(element, bloom, chain, pseudoKind: pseudoKind);
    final known = boxes[element];
    final box = known ?? arena.createElement(atom);
    boxes[element] = box;
    final oldId = switch (known == null) {
      true => pool.initialId,
      false => arena.styleId[box],
    };
    arena.parentIdx[box] = element;
    final newId = _compute(
      box,
      styleId,
      bloom,
      chain,
      pseudoKind: pseudoKind,
      gathered: true,
    );
    arena.parentIdx[box] = DocumentArena.noNode;
    arena.styleId[box] = newId;
    return oldId != newId || known == null;
  }

  /// Writes the `::marker` content of the list item [element] with the
  /// counters in [scopes], when it shows one; whether its text changed.
  bool _countMarker(int element, CounterScopes scopes) {
    final box = _markers[element];
    if (box == null) return false;
    final atom = pool[arena.styleId[box]].rawAtom(Prop.content);
    if (atom < 0) return false;
    final raw = arena.atoms.resolve(atom);
    if (!raw.contains('counter')) return false;
    final text = _contentText(element, raw.trim(), scopes);
    if (_markerContents[element] == text) return false;
    _markerContents[element] = text;
    arena.markDirty(element, DirtyFlags.layout | DirtyFlags.paint);
    return true;
  }

  String? _markerContent(int element, ComputedStyle style) {
    final atom = style.rawAtom(Prop.content);
    if (atom < 0) return null;
    return switch (arena.atoms.resolve(atom).trim().toLowerCase()) {
      'none' => '',
      'normal' || '' => null,
      _ => _generatedText(element, style),
    };
  }

  void _dropPseudo(int element, bool before) {
    _settleBox(arena.pseudoOf(element, before: before));
    arena.setPseudo(element, before: before, pseudo: DocumentArena.noNode);
    arena.markDirty(element, DirtyFlags.layout | DirtyFlags.paint);
  }

  /// The text of `content` for the generated box of [element] (its
  /// `::before` or `::marker` when [before], else its `::after`), or `null`
  /// when there is no box (`none` and `normal`).
  String? _generatedText(
    int element,
    ComputedStyle style, {
    bool before = true,
  }) {
    final atom = style.rawAtom(Prop.content);
    if (atom < 0) return null;
    // Text without `attr()` is the same for every element, so it is kept.
    if (_contentTexts[atom] case final known?) return known.text;
    final raw = arena.atoms.resolve(atom).trim();
    final lower = raw.toLowerCase();
    if (lower == 'none' || lower == 'normal' || lower.isEmpty) {
      _contentTexts[atom] = const _ContentText(null);
      return null;
    }
    // Quotes are those the element's `quotes` names.
    final readsAttributes =
        lower.contains('attr(') ||
        lower.contains('counter') ||
        lower.contains('quote');
    final quotes = switch (lower.contains('quote')) {
      true => _Quotes(_quotesOf(style), _quoteDepth(element, before: before)),
      false => null,
    };
    final text = _contentText(element, raw, null, quotes: quotes);
    if (!readsAttributes) _contentTexts[atom] = _ContentText(text);
    return text;
  }

  /// The open and close marks of each level of `quotes` in [style]: curly
  /// double then single quotes for `auto`, none for `none`.
  List<(String, String)> _quotesOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.quotes);
    if (atom < 0) return _Quotes.auto;
    final marks = <String>[];
    for (final token in ValueParser.tokens(arena.atoms.resolve(atom))) {
      if (token.startsWith('"') || token.startsWith("'")) {
        marks.add(_unescape(token.substring(1, token.length - 1)));
      } else if (token.toLowerCase() == 'none') {
        return const [];
      }
    }
    if (marks.length < 2) return _Quotes.auto;
    return [
      for (var index = 0; index + 1 < marks.length; index += 2)
        (marks[index], marks[index + 1]),
    ];
  }

  /// How many quotes are open before the generated box of [element] (its
  /// `::before` when [before], else its `::after`): those the `::before`
  /// boxes of its ancestors open and close, outermost first, and for an
  /// `::after` its own `::before`'s.
  int _quoteDepth(int element, {required bool before}) {
    final ancestors = <int>[];
    var cursor = arena.flatParent(element);
    while (cursor != DocumentArena.noNode) {
      ancestors.add(cursor);
      cursor = arena.flatParent(cursor);
    }
    var depth = 0;
    for (final ancestor in ancestors.reversed) {
      depth = _afterQuotes(ancestor, depth);
    }
    if (!before) depth = _afterQuotes(element, depth);
    return depth;
  }

  /// [depth] after the quotes the `::before` content of [element] opens and
  /// closes.
  int _afterQuotes(int element, int depth) {
    final box = arena.pseudoOf(element, before: true);
    if (box == DocumentArena.noNode) return depth;
    final atom = pool[arena.styleId[box]].rawAtom(Prop.content);
    if (atom < 0) return depth;
    final steps = _quoteSteps[atom] ??= _quoteStepsOf(
      arena.atoms.resolve(atom),
    );
    var after = depth;
    for (final step in steps) {
      after = math.max(0, after + step);
    }
    return after;
  }

  /// How each quote of the `content` value [raw] moves the depth.
  static List<int> _quoteStepsOf(String raw) {
    if (!raw.contains('quote')) return const [];
    return [
      for (final token in ValueParser.tokens(raw))
        ...switch (token.toLowerCase()) {
          'open-quote' || 'no-open-quote' => const [1],
          'close-quote' || 'no-close-quote' => const [-1],
          _ => const <int>[],
        },
    ];
  }

  String _contentText(
    int element,
    String raw,
    CounterScopes? scopes, {
    _Quotes? quotes,
  }) {
    final marks = quotes ?? _Quotes(_Quotes.auto, 0);
    final buffer = StringBuffer();
    for (final token in ValueParser.tokens(raw)) {
      // What follows a slash is the alternative text, which is not drawn.
      if (token == '/') break;
      if (token.startsWith('"') || token.startsWith("'")) {
        buffer.write(_unescape(token.substring(1, token.length - 1)));
        continue;
      }
      final word = token.toLowerCase();
      if (word.startsWith('attr(') && word.endsWith(')')) {
        final name = token.substring(5, token.length - 1).trim();
        buffer.write(
          arena.attribute(element, arena.atoms.internLower(name)) ?? '',
        );
        continue;
      }
      final isCounter =
          word.startsWith('counter(') || word.startsWith('counters(');
      if (isCounter && word.endsWith(')')) {
        if (scopes != null) buffer.write(counterFunctionText(token, scopes));
        continue;
      }
      switch (word) {
        case 'open-quote':
          buffer.write(marks.open());
        case 'close-quote':
          buffer.write(marks.close());
        case 'no-open-quote':
          marks.open();
        case 'no-close-quote':
          marks.close();
      }
    }
    return buffer.toString();
  }

  /// Resolves CSS escapes in a `content` string: `\A`, `\201C `, `\"`.
  String _unescape(String text) {
    if (!text.contains('\\')) return text;
    final out = StringBuffer();
    var index = 0;
    while (index < text.length) {
      final char = text[index];
      if (char != '\\' || index + 1 >= text.length) {
        out.write(char);
        index++;
        continue;
      }
      var end = index + 1;
      while (end < text.length &&
          end < index + 7 &&
          RegExp(r'[0-9a-fA-F]').hasMatch(text[end])) {
        end++;
      }
      if (end == index + 1) {
        out.write(text[index + 1]);
        index += 2;
        continue;
      }
      final code = int.parse(text.substring(index + 1, end), radix: 16);
      out.writeCharCode(switch (code == 0 || code > 0x10FFFF) {
        true => 0xFFFD,
        false => code,
      });
      index = end;
      if (index < text.length && text[index] == ' ') index++;
    }
    return out.toString();
  }

  /// The style of [node] as [_computeStyle] works it out, noting the
  /// element whose style read the viewport.
  int _compute(
    int node,
    int parentStyleId,
    int bloom,
    int chain, {
    int pseudoKind = PseudoElement.none,
    bool gathered = false,
    bool plain = false,
    Map<int, String>? parentScopeOverride,
  }) {
    final reads = _viewportReads;
    _computeDepth++;
    try {
      return _computeStyle(
        node,
        parentStyleId,
        bloom,
        chain,
        pseudoKind: pseudoKind,
        gathered: gathered,
        plain: plain,
        parentScopeOverride: parentScopeOverride,
      );
    } finally {
      _computeDepth--;
      if (_viewportReads != reads) {
        // A generated box is restyled with its element.
        final element = switch (arena.isPseudo(node)) {
          true => arena.parentIdx[node],
          false => node,
        };
        _viewportNodes.add(element);
      }
    }
  }

  int _computeStyle(
    int node,
    int parentStyleId,
    int bloom,
    int chain, {
    int pseudoKind = PseudoElement.none,
    bool gathered = false,
    bool plain = false,
    Map<int, String>? parentScopeOverride,
  }) {
    stats.nodesStyled++;
    final readsBefore = _viewportReads;
    final parent = pool[parentStyleId];
    if (!gathered) {
      _gather(node, bloom, chain, pseudoKind: pseudoKind);
    }
    final inline = switch (pseudoKind) {
      PseudoElement.none => _inlineBlock(node),
      _ => null,
    };
    if (pseudoKind == PseudoElement.none &&
        arena.tagAtom[node] == Atoms.select) {
      _html?.addBaseSelect(node, inline);
    }
    final animated = switch ((pseudoKind, plain)) {
      (PseudoElement.none, false) => _html?.animated(
        node,
        parentStyleId,
        bloom,
        chain,
      ),
      _ => null,
    };

    final parentNode = switch (arena.isPseudo(node)) {
      true => arena.parentIdx[node],
      false => arena.flatParent(node),
    };
    final parentScope =
        parentScopeOverride ??
        switch (parentNode == DocumentArena.noNode) {
          true => _emptyScope,
          false => _scopes[parentNode] ?? _emptyScope,
        };
    final isRoot = arena.tagAtom[node] == Atoms.html;
    // The custom property scope follows from the parent's scope and the
    // blocks, so a style computed with one is shared along with it.
    final inTopLayer =
        arena.topLayer.isNotEmpty && arena.topLayer.contains(node);
    final shareable = animated == null && !isRoot && !inTopLayer;
    var shareKey = 0;
    if (shareable) {
      shareKey = _shareKey(parentStyleId, inline);
      final shared = _shareCache[shareKey];
      if (shared != null &&
          _isShared(shared, parentStyleId, parentScope, inline)) {
        stats.styleShares++;
        if (shared.readsViewport) _viewportReads++;
        while (_scopes.length <= node) {
          _scopes.add(null);
        }
        _scopes[node] = shared.scope;
        if (!plain && pseudoKind == PseudoElement.none) {
          _html?.noteReadsParent(node, shared.readsParent);
        }
        return shared.styleId;
      }
    }
    final scope = _scopeFor(parentScope, inline, animated);
    while (_scopes.length <= node) {
      _scopes.add(null);
    }
    _scopes[node] = scope;
    _collectAssignments(scope, inline, animated);
    _placeLogical(parent);
    // A flow-relative declaration stands on its physical side before a
    // rollback looks for what sets that side lower in the cascade.
    if (_rollsBack) _resolveRollbacks();

    _kinds.setAll(0, _initialKinds);
    _first.setAll(0, _initialFirst);
    _second.setAll(0, _initialSecond);
    for (final prop in _inheritedProps) {
      _kinds[prop] = parent.kindOf(prop);
      _first[prop] = parent.numberOf(prop);
      _second[prop] = parent.pxOf(prop);
    }
    _styledNode = node;
    _stylingRoot = isRoot;
    _usedContainerUnits = false;
    _readZeroAdvance = false;
    _tookFromParent = false;
    _sawAnchorFunction = false;
    // An inherited color the parent mixed with `currentcolor` is mixed
    // again with this element's.
    _sawCurrentMix = _mixedInherited.any(_carriesMix);
    final rootFont = switch (isRoot) {
      true => 16.0,
      false => _rootFontSize,
    };
    final parentFont = parent.fontSize;
    var lineAt = -1;
    for (var index = 0; index < _assignedProps.length; index++) {
      final prop = _assignedProps[index];
      if (prop == Prop.lineHeight) lineAt = index;
      if (!_isFirstAssigned(prop)) continue;
      _assign(prop, _assignedValues[index], parent, parentFont, rootFont);
    }
    _second[Prop.fontSize] = FontSizes.adjusted(
      _second[Prop.fontSize],
      _first[Prop.fontSize],
      monospace: _isMonospace(_kinds[Prop.fontFamily], _first[Prop.fontFamily]),
      parentMonospace: _isMonospace(
        parent.kindOf(Prop.fontFamily),
        parent.numberOf(Prop.fontFamily),
      ),
    );
    final fontSize = _second[Prop.fontSize];
    // The line height comes before what `lh` in the rest reads; the last
    // one set is the one that holds.
    if (lineAt >= 0) {
      _assign(
        Prop.lineHeight,
        _assignedValues[lineAt],
        parent,
        fontSize,
        rootFont,
      );
    }
    for (var index = 0; index < _assignedProps.length; index++) {
      final prop = _assignedProps[index];
      if (_isFirstAssigned(prop) || prop == Prop.lineHeight) continue;
      _assign(
        _assignedProps[index],
        _assignedValues[index],
        parent,
        fontSize,
        rootFont,
      );
    }
    if (_sawAnchorFunction) {
      _html?.useAnchorFallbacks(parent, fontSize, rootFont);
    }
    _first[Prop.authorDecoration] = _authorDecoration().toDouble();
    _finalize(parent, image: arena.tagAtom[node] == Atoms.img);
    final readsParent = _tookFromParent;
    if (!plain && pseudoKind == PseudoElement.none) {
      _html?.noteReadsParent(node, readsParent);
    }
    final id = pool.intern(_kinds, _first, _second);
    if (isRoot) {
      final root = pool[id];
      final fontSize = root.fontSize;
      final lineMoved = switch (_rootStyle) {
        final before? => !_sameLineHeight(before, root),
        null => false,
      };
      if (fontSize != _rootFontSize || lineMoved) _shareCache.clear();
      _rootFontSize = fontSize;
      _rootStyle = root;
    }
    // A style that measured `ch` is not shared: its element is restyled
    // alone when the fonts change.
    if (shareable && !_usedContainerUnits && !_readZeroAdvance) {
      if (_shareCache.length >= _maxShared) _shareCache.clear();
      _shareCache[shareKey] = _SharedStyle(
        parentStyleId,
        parentScope,
        List<int>.generate(
          _matchBlocks.length,
          (index) => _matchBlocks[index].id,
        ),
        inline?.id ?? -1,
        id,
        scope,
        readsParent: readsParent,
        readsViewport: _viewportReads != readsBefore,
      );
    }
    return id;
  }

  /// The values animations set on [node] now, after its style without
  /// them is kept in [baseStyleId].
  DeclarationBlock? _animated(
    int node,
    int parentStyleId,
    int bloom,
    int chain,
  ) {
    final animated = animationOverrides[node];
    switch (animated) {
      case null:
        if (baseStyleId.isNotEmpty) baseStyleId.remove(node);
      case _:
        baseStyleId[node] = _compute(
          node,
          parentStyleId,
          bloom,
          chain,
          gathered: true,
          plain: true,
        );
    }
    return animated;
  }

  /// Whether [prop] is read while other values are assigned: the font, for
  /// units that follow it, and the colour scheme, for system colors.
  static bool _isFirstAssigned(int prop) =>
      prop == Prop.fontSize ||
      prop == Prop.fontFamily ||
      prop == Prop.fontWeight ||
      prop == Prop.fontStyle ||
      prop == Prop.colorScheme;

  /// The scope of custom properties for the element being computed, built
  /// once for each parent scope and set of blocks that declare any.
  Map<int, String> _scopeFor(
    Map<int, String> parentScope,
    DeclarationBlock? inline,
    DeclarationBlock? animated,
  ) {
    final declares =
        (inline != null && inline.hasCustom) ||
        _matchBlocks.any((block) => block.hasCustom);
    final dirtyParent = parentScope.containsKey(_dirtyScope);
    if (!declares && !dirtyParent) return parentScope;
    if (animated != null) return _buildScope(parentScope, inline, animated);
    final inlineId = switch (inline) {
      final block? when block.hasCustom => block.id,
      _ => -1,
    };
    if (_scopeMemo.find(parentScope, _matchBlocks, inlineId)
        case final known?) {
      return known;
    }
    final built = _buildScope(parentScope, inline, null);
    _scopeMemo.remember(parentScope, _matchBlocks, inlineId, built);
    return built;
  }

  int _shareKey(int parentStyleId, DeclarationBlock? inline) {
    var hash = parentStyleId + 0x9E3779B1;
    for (final block in _matchBlocks) {
      hash = ((hash ^ block.id) * 0x01000193) & 0x7FFFFFFF;
    }
    return ((hash ^ (inline?.id ?? -1)) * 0x01000193) & 0x7FFFFFFF;
  }

  bool _isShared(
    _SharedStyle shared,
    int parentStyleId,
    Map<int, String> parentScope,
    DeclarationBlock? inline,
  ) {
    if (shared.parentStyleId != parentStyleId) return false;
    if (shared.inlineId != (inline?.id ?? -1)) return false;
    if (!identical(shared.parentScope, parentScope)) return false;
    if (shared.blockIds.length != _matchBlocks.length) return false;
    for (var index = 0; index < _matchBlocks.length; index++) {
      if (shared.blockIds[index] != _matchBlocks[index].id) return false;
    }
    return true;
  }

  /// Mixes each `color-mix()` with `currentcolor` of the element being
  /// styled: `color` with the parent's color, which its children inherit
  /// mixed; the others with its own, keeping the mix beside the color, so
  /// a child that inherits one mixes it again with its own color, as
  /// Chrome computes them.
  void _mixCurrentColor(ComputedStyle parent) {
    if (_carriesMix(Prop.color)) {
      _first[Prop.color] = _mixed(
        _second[Prop.color],
        parent.numberOf(Prop.color).toInt(),
      ).toDouble();
      _second[Prop.color] = 0;
    }
    final color = _first[Prop.color].toInt();
    for (var prop = 0; prop < Prop.count; prop++) {
      if (!_carriesMix(prop)) continue;
      _first[prop] = _mixed(_second[prop], color).toDouble();
    }
  }

  /// The inherited colors other than `color`, which a parent's mix with
  /// `currentcolor` reaches mixed again.
  static const List<int> _mixedInherited = [
    Prop.fill,
    Prop.stroke,
    Prop.textFillColor,
    Prop.accentColor,
  ];

  /// Whether [prop] holds a color with a mix with `currentcolor` kept
  /// beside it, in the lane a color leaves empty.
  bool _carriesMix(int prop) =>
      _kinds[prop] == ValueKind.color && _second[prop] != 0;

  static const double _mixMark = 1125899906842624; // 2^50
  static const double _shareUnit = 4294967296; // 2^32

  /// The other color of a mix and the share of `currentcolor` in it, 0 to
  /// 1 in steps of 1/65536, in one number above [_mixMark].
  static double _packedMix(int other, double share) =>
      _mixMark + (share * 65536).round() * _shareUnit + other;

  /// The mix [packed] holds worked out with [current] as `currentcolor`.
  static int _mixed(double packed, int current) {
    final rest = packed - _mixMark;
    final share = (rest / _shareUnit).floorToDouble();
    final other = (rest - share * _shareUnit).toInt();
    return CssColor.mixed(current, share / 65536, other);
  }

  void _finalize(ComputedStyle parent, {bool image = false}) {
    if (_first[Prop.display].toInt() == Kw.tableCaption) {
      _first[Prop.display] = Kw.block * 1.0;
      _first[Prop.tableCaption] = 1;
    }
    // A picture is laid out as an inline block whatever its display says;
    // that it said `inline` is kept for its fallback.
    if (image && _first[Prop.display].toInt() == Kw.inline) {
      _first[Prop.display] = Kw.inlineBlock * 1.0;
      _first[Prop.replacedInline] = 1;
    }
    _html?.clampLines();
    if (_kinds[Prop.color] == ValueKind.currentColor) {
      _kinds[Prop.color] = parent.kindOf(Prop.color);
      _first[Prop.color] = parent.numberOf(Prop.color);
    }
    if (_sawCurrentMix) _mixCurrentColor(parent);
    final color = _first[Prop.color];
    // A background of `currentcolor` is the box's own color, which is not
    // handed down as the keyword.
    if (_kinds[Prop.backgroundColor] == ValueKind.currentColor) {
      _kinds[Prop.backgroundColor] = ValueKind.color;
      _first[Prop.backgroundColor] = color;
    }
    // What follows sets out boxes: borders, form controls, floats, the top
    // layer and blockification. The elements of a standalone SVG draw by
    // their own geometry, so its engine stops here and an app that shows
    // only pictures leaves that code out.
    if (_html == null) return;
    const sides = [
      (Prop.borderTopColor, Prop.borderTopStyle, Prop.borderTopWidth),
      (Prop.borderRightColor, Prop.borderRightStyle, Prop.borderRightWidth),
      (Prop.borderBottomColor, Prop.borderBottomStyle, Prop.borderBottomWidth),
      (Prop.borderLeftColor, Prop.borderLeftStyle, Prop.borderLeftWidth),
    ];
    var defaultShade = 0;
    for (var side = 0; side < sides.length; side++) {
      final (colorProp, styleProp, widthProp) = sides[side];
      final style = _first[styleProp].toInt();
      if (_kinds[colorProp] == ValueKind.currentColor) {
        _kinds[colorProp] = ValueKind.color;
        _first[colorProp] = color;
        final shaded = switch (style) {
          Kw.inset || Kw.outset || Kw.groove || Kw.ridge => true,
          _ => false,
        };
        if (shaded) defaultShade |= 1 << side;
      }
      if (style == Kw.none || style == Kw.hidden) {
        _kinds[widthProp] = ValueKind.length;
        _first[widthProp] = 0;
        _second[widthProp] = 0;
        continue;
      }
      // Browsers draw a border in whole device pixels: a thin one still shows
      // as one, a thick one loses its fraction.
      final width = _second[widthProp];
      if (_kinds[widthProp] == ValueKind.length && width > 0) {
        _second[widthProp] = switch (width < 1) {
          true => 1,
          false => width.floorToDouble(),
        };
      }
    }
    _first[Prop.borderDefaultShade] = defaultShade.toDouble();
    // A column rule is as wide as a border of its width would be, though
    // Chrome keeps the width of a rule of no style.
    final ruleWidth = _second[Prop.columnRuleWidth];
    if (_kinds[Prop.columnRuleWidth] == ValueKind.length && ruleWidth > 0) {
      _second[Prop.columnRuleWidth] = switch (ruleWidth < 1) {
        true => 1,
        false => ruleWidth.floorToDouble(),
      };
    }
    // A select the platform draws has the line height of its font, whatever
    // the page asks for; one with `appearance: none` or `base-select` takes
    // the page's.
    final appearance = _first[Prop.appearance].toInt();
    final drawnSelect =
        arena.tagAtom[_styledNode] == Atoms.select &&
        appearance != Kw.none &&
        appearance != Kw.baseSelect;
    if (drawnSelect) {
      _kinds[Prop.lineHeight] = ValueKind.normal;
      _first[Prop.lineHeight] = 0;
      _second[Prop.lineHeight] = 0;
    }
    // A checkbox or radio button the platform draws takes no padding and no
    // border, as Blink's theme resets them.
    if (_isDrawnToggle(_styledNode)) {
      for (final side in const [
        Prop.paddingTop,
        Prop.paddingRight,
        Prop.paddingBottom,
        Prop.paddingLeft,
      ]) {
        _kinds[side] = ValueKind.length;
        _first[side] = 0;
        _second[side] = 0;
      }
      for (final side in const [
        Prop.borderTopWidth,
        Prop.borderRightWidth,
        Prop.borderBottomWidth,
        Prop.borderLeftWidth,
      ]) {
        _second[side] = 0;
      }
    }
    // `match-parent` is the parent's alignment, its start or end the side
    // the parent's direction puts it on.
    if (_first[Prop.textAlign].toInt() == Kw.matchParent) {
      final fromRight = parent.keywordOf(Prop.direction) == Kw.rtl;
      _first[Prop.textAlign] = switch ((
        parent.keywordOf(Prop.textAlign),
        fromRight,
      )) {
        (Kw.start, false) || (Kw.end, true) => Kw.left * 1.0,
        (Kw.start, true) || (Kw.end, false) => Kw.right * 1.0,
        (Kw.matchParent, _) => Kw.start * 1.0,
        (final align, _) => align * 1.0,
      };
    }
    // A float or a clear toward the start or the end of the line takes the
    // side the direction of its containing block puts it on.
    for (final prop in const [Prop.float, Prop.clear]) {
      final side = _first[prop].toInt();
      if (side != Kw.inlineStart && side != Kw.inlineEnd) continue;
      final fromRight =
          _blockAround(parent).keywordOf(Prop.direction) == Kw.rtl;
      _first[prop] = switch ((side == Kw.inlineStart, fromRight)) {
        (true, false) || (false, true) => Kw.left * 1.0,
        _ => Kw.right * 1.0,
      };
    }
    // A table sets the `-webkit-` alignments that `<center>` and `align`
    // hand down back to the start, as Blink does.
    if (arena.tagAtom[_styledNode] == Atoms.table) {
      final align = _first[Prop.textAlign].toInt();
      if (align == Kw.webkitCenter ||
          align == Kw.webkitLeft ||
          align == Kw.webkitRight) {
        _first[Prop.textAlign] = Kw.start * 1.0;
      }
    }
    if (_hiddenByClosedDetails(_styledNode)) {
      _first[Prop.display] = Kw.none * 1.0;
      return;
    }
    var position = _first[Prop.position].toInt();
    // An element of the top layer is never laid out in the flow around it.
    final atTop =
        arena.topLayer.isNotEmpty && arena.topLayer.contains(_styledNode);
    if (atTop && position != Kw.absolute && position != Kw.fixed) {
      position = Kw.absolute;
      _first[Prop.position] = position * 1.0;
    }
    final isContents = switch (_first[Prop.display].toInt()) {
      Kw.contents ||
      Kw.tableRowGroup ||
      Kw.tableHeaderGroup ||
      Kw.tableFooterGroup => true,
      _ => false,
    };
    if (atTop && isContents) _first[Prop.display] = Kw.block * 1.0;
    final outOfFlow = position == Kw.absolute || position == Kw.fixed;
    final hasNegativeZ =
        _kinds[Prop.zIndex] == ValueKind.number &&
        _first[Prop.zIndex] < 0 &&
        position != Kw.staticPosition;
    if (hasNegativeZ) usesNegativeZIndex = true;
    final threeD =
        _kinds[Prop.perspective] == ValueKind.length ||
        _first[Prop.transformStyle].toInt() == Kw.preserve3d ||
        _first[Prop.backfaceVisibility].toInt() == Kw.hidden;
    if (threeD) uses3D = true;
    if (_first[Prop.writingMode].toInt() != Kw.horizontalTb) {
      usesVerticalWriting = true;
    }
    final floated = !outOfFlow && _first[Prop.float].toInt() != Kw.none;
    if (floated) usesFloats = true;
    if (_kinds[Prop.anchorName] == ValueKind.atom) usesAnchors = true;
    // A flex or grid item is a block box whatever it says, as an absolutely
    // positioned or floated box is.
    // The boxes of an old flexible box grow and shrink by their
    // `-webkit-box-flex`, 0 unless set, so they keep their size, and stand
    // in the order of their `-webkit-box-ordinal-group`, 1 unless set, as
    // the anonymous boxes its inline ones run into stand.
    final oldBox = switch (parent.specifiedDisplay) {
      Kw.webkitBox || Kw.webkitInlineBox => true,
      _ => false,
    };
    if (oldBox) {
      final flex = _first[Prop.webkitBoxFlex];
      _kinds[Prop.flexGrow] = ValueKind.number;
      _first[Prop.flexGrow] = flex;
      _kinds[Prop.flexShrink] = ValueKind.number;
      _first[Prop.flexShrink] = flex;
      _kinds[Prop.order] = ValueKind.number;
      _first[Prop.order] = _first[Prop.webkitBoxOrdinalGroup] - 1;
    }
    final item = switch (parent.display) {
      _ when oldBox => false,
      Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => true,
      // The children of a `contents` box stand in its parent's place.
      Kw.contents => parent.numberOf(Prop.contentsItems) == 1,
      _ => false,
    };
    if (item && _first[Prop.display].toInt() == Kw.contents) {
      _first[Prop.contentsItems] = 1;
    }
    // A legend is a block box whatever it says, as Blink computes it: the
    // legend a fieldset renders in its border must be one, and Blink picks
    // that legend during layout, so it makes them all blocks.
    final legend = arena.tagAtom[_styledNode] == Atoms.legend;
    if (!outOfFlow && !floated && !item && !legend) return;
    final blockified = switch (_first[Prop.display].toInt()) {
      Kw.inline || Kw.inlineBlock => Kw.block,
      Kw.webkitInlineBox => Kw.webkitBox,
      Kw.inlineFlex => Kw.flex,
      Kw.inlineGrid => Kw.grid,
      Kw.inlineTable => Kw.table,
      Kw.tableRowGroup ||
      Kw.tableHeaderGroup ||
      Kw.tableFooterGroup ||
      Kw.tableRow ||
      Kw.tableCell => Kw.block,
      final other => other,
    };
    final wasInline = switch (_first[Prop.display].toInt()) {
      Kw.inline ||
      Kw.inlineBlock ||
      Kw.webkitInlineBox ||
      Kw.inlineFlex ||
      Kw.inlineGrid ||
      Kw.inlineTable => true,
      _ => false,
    };
    if (outOfFlow && wasInline) _first[Prop.inlineOrigin] = 1;
    _first[Prop.display] = blockified * 1.0;
  }

  /// A `-webkit-box` laid out vertically with a `-webkit-line-clamp` is a
  /// `flow-root` cut after that many lines, an inline one an
  /// `inline-block`, as Chrome computes them.
  void _clampLines() {
    final display = _first[Prop.display].toInt();
    final box = display == Kw.webkitBox || display == Kw.webkitInlineBox;
    final clamps =
        box &&
        _kinds[Prop.webkitLineClamp] == ValueKind.number &&
        _first[Prop.webkitBoxOrient].toInt() == Kw.vertical;
    if (box && !clamps) {
      // Otherwise it is Chrome's old flexible box: a flex container down
      // its orientation, on one line, its boxes packed and aligned as its
      // own properties say.
      final reversed = _first[Prop.webkitBoxDirection].toInt() == Kw.reverse;
      _first[Prop.flexDirection] = switch ((
        _first[Prop.webkitBoxOrient].toInt(),
        reversed,
      )) {
        (Kw.vertical, true) => Kw.columnReverse * 1.0,
        (Kw.vertical, false) => Kw.column * 1.0,
        (_, true) => Kw.rowReverse * 1.0,
        _ => Kw.row * 1.0,
      };
      _first[Prop.flexWrap] = Kw.nowrap * 1.0;
      _kinds[Prop.justifyContent] = ValueKind.keyword;
      _first[Prop.justifyContent] = switch (_first[Prop.webkitBoxPack]
          .toInt()) {
        Kw.end => Kw.flexEnd * 1.0,
        Kw.center => Kw.center * 1.0,
        Kw.justify => Kw.spaceBetween * 1.0,
        _ => Kw.flexStart * 1.0,
      };
      _second[Prop.justifyContent] = 0;
      _kinds[Prop.alignItems] = ValueKind.keyword;
      _first[Prop.alignItems] = switch (_first[Prop.webkitBoxAlign].toInt()) {
        Kw.start => Kw.flexStart * 1.0,
        Kw.end => Kw.flexEnd * 1.0,
        Kw.center => Kw.center * 1.0,
        Kw.baseline => Kw.baseline * 1.0,
        _ => Kw.stretch * 1.0,
      };
      _second[Prop.alignItems] = 0;
      return;
    }
    if (!clamps) return;
    _first[Prop.lineClamp] = _first[Prop.webkitLineClamp];
    _first[Prop.display] = switch (display) {
      Kw.webkitBox => Kw.flowRoot * 1.0,
      _ => Kw.inlineBlock * 1.0,
    };
  }

  /// Whether [node] is a checkbox or radio button the platform draws, one
  /// without `appearance: none`.
  bool _isDrawnToggle(int node) {
    if (arena.tagAtom[node] != Atoms.input) return false;
    if (_first[Prop.appearance].toInt() == Kw.none) return false;
    final type = arena.attribute(node, Atoms.typeAttr)?.toLowerCase();
    return type == 'checkbox' || type == 'radio';
  }

  /// Whether [node] is what a closed `details` holds besides its summary.
  /// Chrome keeps that in a slot it does not render, so no author `display`
  /// brings it back as it would past the user-agent rule alone.
  bool _hiddenByClosedDetails(int node) {
    if (arena.isPseudo(node)) return false;
    final details = arena.flatParent(node);
    if (details == DocumentArena.noNode ||
        arena.tagAtom[details] != Atoms.details) {
      return false;
    }
    if (arena.hasAttribute(details, _openAtom)) return false;
    if (arena.tagAtom[node] != Atoms.summary) return true;
    var sibling = arena.flatFirstChild(details);
    while (sibling != node) {
      if (arena.tagAtom[sibling] == Atoms.summary) return true;
      sibling = arena.flatNextSibling(sibling);
    }
    return false;
  }

  /// A `min()`, `max()` or `clamp()` length: pixels when no percentage is in
  /// it, otherwise kept as a registered expression for layout to evaluate.
  void _assignMath(
    int prop,
    MathExpr math,
    double fontSize,
    double rootFont, {
    double? chWidth,
    ComputedStyle? parent,
  }) {
    final (lineHeight, rootLineHeight) = switch ((math.usesLh, parent)) {
      (true, final from?) => _lineHeights(prop, from),
      _ => (null, null),
    };
    final (containerWidth, containerHeight) = switch (math.usesContainerUnits) {
      true => _containerBasis(),
      false => (0.0, 0.0),
    };
    final resolved = math.resolved(
      fontSize,
      rootFont,
      _environment.width,
      _environment.height,
      containerWidth: containerWidth,
      containerHeight: containerHeight,
      chWidth: chWidth,
      lineHeight: lineHeight,
      rootLineHeight: rootLineHeight,
    );
    _kinds[prop] = ValueKind.length;
    if (!resolved.hasPercent || prop == Prop.fontSize) {
      _first[prop] = 0;
      _second[prop] = resolved.evaluate(fontSize);
      return;
    }
    _first[prop] = MathRegistry.register(resolved) * 1.0;
    _second[prop] = MathRegistry.marker;
  }

  /// The advance of `0` that `ch` in [prop] of the element being styled
  /// stands for: in the parent's font for `font-size`, in its own font
  /// otherwise; `null` when no one measures fonts.
  double? _chWidth(int prop, ComputedStyle parent) {
    final measure = zeroAdvance;
    if (measure == null) return null;
    _readZeroAdvance = true;
    if (_styledNode >= 0) _zeroReaders.add(_styledNode);
    return switch (prop == Prop.fontSize) {
      true => measure(parent),
      false => measure(_styling),
    };
  }

  /// The x-height that `ex` in [prop] of the element being styled stands
  /// for: in the parent's font for `font-size`, in its own font otherwise;
  /// `null` when no one measures fonts.
  double? _exHeight(int prop, ComputedStyle parent) {
    final measure = xHeight;
    if (measure == null) return null;
    _readZeroAdvance = true;
    if (_styledNode >= 0) _zeroReaders.add(_styledNode);
    return switch (prop == Prop.fontSize) {
      true => measure(parent),
      false => measure(_styling),
    };
  }

  /// What `lh` and `rlh` in [prop] of the element being styled stand for:
  /// the parent's line height for `font-size` and `line-height`, its own
  /// otherwise, and the root's, its own on the root.
  (double, double) _lineHeights(int prop, ComputedStyle parent) {
    final ofParent = prop == Prop.fontSize || prop == Prop.lineHeight;
    final own = switch (ofParent) {
      true => _lineHeightOf(parent),
      false => _lineHeightOf(_styling),
    };
    final root = switch ((_stylingRoot, _rootStyle)) {
      (true, _) => own,
      (false, final style?) => _lineHeightOf(style),
      (false, null) => defaultLineHeightEms * _rootFontSize,
    };
    return (own, root);
  }

  static bool _sameLineHeight(ComputedStyle one, ComputedStyle other) =>
      one.kindOf(Prop.lineHeight) == other.kindOf(Prop.lineHeight) &&
      one.numberOf(Prop.lineHeight) == other.numberOf(Prop.lineHeight) &&
      one.pxOf(Prop.lineHeight) == other.pxOf(Prop.lineHeight) &&
      one.fontSize == other.fontSize;

  /// The computed line height of [style] in pixels, the font's own for
  /// `normal`, as Chrome resolves `lh` against it.
  double _lineHeightOf(ComputedStyle style) {
    switch (style.kindOf(Prop.lineHeight)) {
      case ValueKind.number:
        return style.numberOf(Prop.lineHeight) * style.fontSize;
      case ValueKind.length:
        return style.pxOf(Prop.lineHeight);
    }
    final measure = normalLineHeight;
    if (measure == null) return defaultLineHeightEms * style.fontSize;
    _readZeroAdvance = true;
    if (_styledNode >= 0) _zeroReaders.add(_styledNode);
    return measure(style);
  }

  /// What container query units of the element being styled measure
  /// against: its container's content box, or the viewport without one.
  (double, double) _containerBasis() {
    _usedContainerUnits = true;
    return containerUnitBasis(_styledNode);
  }

  /// What container query units in a value of [node] measure against, such
  /// as a grid track size layout reads: its container's content box, or the
  /// viewport without one. The container is restyled when it resizes.
  (double, double) containerUnitBasis(int node) {
    final size = _html?.containers.sizeForUnits(node);
    if (size == null) return (_environment.width, _environment.height);
    final (width, height) = size;
    return (
      width,
      switch (height < 0) {
        true => _environment.height,
        false => height,
      },
    );
  }

  void _assign(
    int prop,
    CssValue value,
    ComputedStyle parent,
    double fontSize,
    double rootFont,
  ) {
    _assignValue(prop, value, parent, fontSize, rootFont);
    final sizesPicture =
        (prop == Prop.width || prop == Prop.height) &&
        _styledNode >= 0 &&
        arena.tagAtom[_styledNode] == Atoms.img;
    if (sizesPicture) _noteAutoSize(prop);
  }

  /// Notes in [Prop.autoSizes] whether the page set [prop], `width` or
  /// `height`, to `auto`.
  void _noteAutoSize(int prop) {
    final bit = switch (prop == Prop.width) {
      true => 1,
      false => 2,
    };
    final bits = _first[Prop.autoSizes].toInt();
    _first[Prop.autoSizes] = switch (_kinds[prop] == ValueKind.auto) {
      true => (bits | bit) * 1.0,
      false => (bits & ~bit) * 1.0,
    };
  }

  void _assignValue(
    int prop,
    CssValue value,
    ComputedStyle parent,
    double fontSize,
    double rootFont,
  ) {
    switch (value.kind) {
      case ValueKind.inherit:
        if (!PropertyTable.infos[prop].inherited) _tookFromParent = true;
        _kinds[prop] = parent.kindOf(prop);
        _first[prop] = parent.numberOf(prop);
        _second[prop] = parent.pxOf(prop);
        if (_carriesMix(prop)) _sawCurrentMix = true;
      case ValueKind.initial:
        _kinds[prop] = _initialKinds[prop];
        _first[prop] = _initialFirst[prop];
        _second[prop] = _initialSecond[prop];
      case ValueKind.unsetKeyword || ValueKind.revert || ValueKind.revertLayer:
        final inherits = PropertyTable.infos[prop].inherited;
        _kinds[prop] = switch (inherits) {
          true => parent.kindOf(prop),
          false => _initialKinds[prop],
        };
        _first[prop] = switch (inherits) {
          true => parent.numberOf(prop),
          false => _initialFirst[prop],
        };
        _second[prop] = switch (inherits) {
          true => parent.pxOf(prop),
          false => _initialSecond[prop],
        };
      case ValueKind.length:
        if (value.vw != 0 || value.vh != 0 || value.math != null) {
          _usesViewportUnits = true;
          _viewportReads++;
          if (_computeDepth == 0) _viewportReadOutside = true;
        }
        final chWidth = switch (value.usesCh) {
          true => _chWidth(prop, parent),
          false => null,
        };
        if (value.math case final math?) {
          _assignMath(
            prop,
            math,
            fontSize,
            rootFont,
            chWidth: chWidth,
            parent: parent,
          );
          if (prop == Prop.fontSize) _first[prop] = FontSizes.absolute;
          return;
        }
        final (
          containerWidth,
          containerHeight,
        ) = switch (value.usesContainerUnits) {
          true => _containerBasis(),
          false => (0.0, 0.0),
        };
        _kinds[prop] = ValueKind.length;
        _first[prop] = switch (prop == Prop.fontSize) {
          true => FontSizes.originOf(value, parent.numberOf(Prop.fontSize)),
          false => value.percent,
        };
        _second[prop] = value.resolvePx(
          fontSize: fontSize,
          rootFontSize: rootFont,
          viewportWidth: _environment.width,
          viewportHeight: _environment.height,
          containerWidth: containerWidth,
          containerHeight: containerHeight,
          chWidth: chWidth,
          exHeight: switch (value.usesEx) {
            true => _exHeight(prop, parent),
            false => null,
          },
        );
      case ValueKind.currentMix:
        _kinds[prop] = ValueKind.color;
        _first[prop] = value.number;
        _second[prop] = _packedMix(value.number.toInt(), value.px);
        _sawCurrentMix = true;
      case ValueKind.schemeColor:
        final bits = colorSchemes.bitsOf(
          _kinds[Prop.colorScheme],
          _first[Prop.colorScheme],
        );
        _kinds[prop] = ValueKind.color;
        _first[prop] = switch (colorSchemes.isDark(bits)) {
          true => value.px,
          false => value.number,
        };
        _second[prop] = 0;
      case ValueKind.keyword:
        _kinds[prop] = ValueKind.number;
        if (prop == Prop.fontWeight) {
          _first[prop] = _relativeWeight(
            value.number.toInt(),
            parent.fontWeight,
          );
          return;
        }
        _kinds[prop] = ValueKind.keyword;
        _first[prop] = value.number;
        // A flag beside the keyword, as `safe` of an alignment.
        _second[prop] = value.px;
      case ValueKind.atom:
        if (AnchorFallbacks.isAnchorProp(prop)) _sawAnchorFunction = true;
        _kinds[prop] = value.kind;
        _first[prop] = switch (prop == Prop.backgroundPosition ||
            prop == Prop.maskPosition) {
          true => _html?.mergedPosition(prop, value.number) ?? value.number,
          false => value.number,
        };
        _second[prop] = 0;
      default:
        _kinds[prop] = value.kind;
        _first[prop] = value.number;
        _second[prop] = 0;
    }
  }

  /// The position [atom] stands for, which a `background-position-x` or
  /// `-y` declaration makes of one axis, laid over what [prop] holds now.
  double _mergedPosition(int prop, double atom) {
    final text = arena.atoms.resolve(atom.toInt());
    if (!PositionValue.isPartial(text)) return atom;
    final current = switch (_kinds[prop] == ValueKind.atom) {
      true => arena.atoms.resolve(_first[prop].toInt()),
      false => null,
    };
    return arena.atoms.intern(PositionValue.merge(current, text)) * 1.0;
  }

  /// Whether a property that may hold `anchor()` or `anchor-size()` was
  /// assigned one for the element being styled.
  var _sawAnchorFunction = false;

  /// Whether a value of the element being styled mixes with `currentcolor`,
  /// which [_finalize] mixes once the color is known.
  var _sawCurrentMix = false;

  /// Replaces the anchor functions of a box that is not absolutely
  /// positioned by their fallbacks, as they name no anchor there; a value
  /// with one that has none is not valid, so the property is unset.
  void _useAnchorFallbacks(ComputedStyle parent, double fontSize, double root) {
    final position = _first[Prop.position].toInt();
    if (position == Kw.absolute || position == Kw.fixed) return;
    for (final prop in AnchorFallbacks.props) {
      if (_kinds[prop] != ValueKind.atom) continue;
      final text = arena.atoms.resolve(_first[prop].toInt());
      final substituted = AnchorFallbacks.substitute(text);
      final values = switch (substituted) {
        final value? => parser.expandResolved(
          PropertyTable.infos[prop].name,
          value,
        ),
        null => null,
      };
      if (values == null || values.isEmpty) {
        _assign(prop, CssValue.initial, parent, fontSize, root);
        continue;
      }
      for (final (:prop, :value) in values) {
        _assign(prop, value, parent, fontSize, root);
      }
    }
  }

  final Map<int, bool> _monospaceFamilies = {};

  /// Whether a font family lane of [kind] and [number] names the generic
  /// `monospace` alone.
  bool _isMonospace(int kind, double number) {
    if (kind != ValueKind.atom) return false;
    final atom = number.toInt();
    return _monospaceFamilies[atom] ??= FontSizes.isMonospace(
      arena.atoms.resolve(atom),
    );
  }

  static double _relativeWeight(int keyword, double inherited) {
    if (keyword == Kw.bolder) {
      if (inherited < 350) return 400;
      if (inherited < 550) return 700;
      return 900;
    }
    if (inherited < 550) return 100;
    if (inherited < 750) return 400;
    return 700;
  }

  DeclarationBlock? _inlineBlock(int node) {
    final text = arena.attribute(node, Atoms.style);
    if (text == null || text.isEmpty) return null;
    final applied = styleAttributes.effective(node, text);
    if (applied.isEmpty) return null;
    if (_inlineCache[applied] case final cached?) return cached;
    if (_inlineCache.length > 1024) _inlineCache.clear();
    return _inlineCache[applied] = parser.parseInline(applied);
  }

  /// Whether every custom property in [declared] is a plain value the
  /// parent's scope already holds, so declaring it changes nothing.
  bool _repeatsParent(Map<int, String> declared, Map<int, String> parent) {
    for (final entry in declared.entries) {
      final text = entry.value;
      if (parent[entry.key] != text) return false;
      if (_nonInheriting.contains(entry.key)) return false;
      if (text.contains('var(')) return false;
      final keyword = text.trim().toLowerCase();
      const wide = {'initial', 'inherit', 'unset', 'revert', 'revert-layer'};
      if (wide.contains(keyword)) return false;
    }
    return true;
  }

  Map<int, String> _buildScope(
    Map<int, String> parentScope,
    DeclarationBlock? inline,
    DeclarationBlock? animated,
  ) {
    Map<int, String>? own;
    void visit(DeclarationBlock block, bool important) {
      for (final declaration in block.declarations) {
        if (declaration.kind != DeclarationKind.custom) continue;
        if (declaration.important != important) continue;
        (own ??= {})[arena.atoms.intern(declaration.name)] = declaration.raw;
      }
    }

    for (final important in const [false, true]) {
      final order = switch (important) {
        true => _importantOrder(),
        false => null,
      };
      for (var at = 0; at < _matchBlocks.length; at++) {
        final index = switch (order) {
          final indices? => indices[at],
          null => at,
        };
        visit(_matchBlocks[index], important);
      }
      if (inline != null) visit(inline, important);
      if (animated != null && !important) visit(animated, important);
    }
    final declared = own;
    final dirtyParent = parentScope.containsKey(_dirtyScope);
    if (declared == null && !dirtyParent) return parentScope;

    // Rules like `*, ::before { --gap: 0 }` set the same values on every
    // element; when nothing changes the parent's scope is shared as it is.
    if (declared != null &&
        !dirtyParent &&
        _repeatsParent(declared, parentScope)) {
      return parentScope;
    }

    // A custom property may name one declared later, even in another sheet,
    // so each is resolved on demand; a cycle leaves it invalid.
    final working = Map.of(parentScope);
    if (dirtyParent) {
      working.remove(_dirtyScope);
      for (final atom in _nonInheriting) {
        working.remove(atom);
      }
    }
    if (declared == null) return working;
    final done = <int>{};
    final visiting = <int>{};
    String? resolve(int atom) {
      final text = declared[atom];
      if (text == null || done.contains(atom)) {
        return working[atom] ?? _registered[atom];
      }
      if (!visiting.add(atom)) return null;
      // Custom properties inherit, so `inherit` and `unset` keep the parent's
      // value, and `initial` is the guaranteed-invalid value that makes a
      // `var()` fall back. No origin below the author's sets one, so `revert`
      // and `revert-layer` end as `unset`.
      final keyword = text.trim().toLowerCase();
      final String? value;
      switch (keyword) {
        case 'initial':
          value = null;
        case 'inherit' || 'unset' || 'revert' || 'revert-layer':
          value = parentScope[atom] ?? _registered[atom];
        default:
          value = _substitute(text, resolve, 0);
      }
      visiting.remove(atom);
      done.add(atom);
      switch (value) {
        case final found?:
          working[atom] = found;
        case null:
          working.remove(atom);
      }
      return value;
    }

    for (final atom in declared.keys) {
      resolve(atom);
      if (_nonInheriting.contains(atom)) working[_dirtyScope] = '';
    }
    return working;
  }

  void _collectAssignments(
    Map<int, String> scope,
    DeclarationBlock? inline,
    DeclarationBlock? animated,
  ) {
    _assignedProps.clear();
    _assignedValues.clear();
    _assignedLogical.clear();
    _assignedRanks.clear();
    _rollsBack = false;
    void visit(DeclarationBlock block, int rank, bool important) {
      void add(int prop, CssValue value, {required bool logical}) {
        if (logical) _assignedLogical.add(_assignedProps.length);
        _assignedProps.add(prop);
        _assignedValues.add(value);
        _assignedRanks.add(rank);
        final kind = value.kind;
        if (kind == ValueKind.revert || kind == ValueKind.revertLayer) {
          _rollsBack = true;
        }
      }

      for (final declaration in block.declarations) {
        if (declaration.important != important) continue;
        switch (declaration.kind) {
          case DeclarationKind.custom:
            continue;
          case DeclarationKind.longhand:
            final value = declaration.value;
            if (value == null) continue;
            add(declaration.prop, value, logical: declaration.logical);
          case DeclarationKind.deferred:
            final substituted = _substitute(
              declaration.raw,
              (atom) => scope[atom] ?? _registered[atom],
              0,
            );
            // A value that is invalid once its variables are put in makes
            // the property `unset`, rather than leaving an earlier rule's.
            final expanded = switch (substituted) {
              final text? =>
                _expand(declaration, text) ?? _expand(declaration, 'unset'),
              null => _expand(declaration, 'unset'),
            };
            if (expanded == null) continue;
            final logical = declaration.logical;
            for (final longhand in expanded) {
              add(longhand.prop, longhand.value, logical: logical);
            }
        }
      }
    }

    for (final important in const [false, true]) {
      if (important) _importantFrom = _assignedProps.length;
      final order = switch (important) {
        true => _importantOrder(),
        false => null,
      };
      for (var at = 0; at < _matchBlocks.length; at++) {
        final index = switch (order) {
          final indices? => indices[at],
          null => at,
        };
        visit(_matchBlocks[index], _rankOf(_matchKeys[index]), important);
      }
      if (inline != null) visit(inline, _authorTopRank, important);
      if (animated != null && !important) {
        visit(animated, _authorTopRank, important);
      }
    }
  }

  /// The [AuthorDecoration] bits of the assignments last gathered: the
  /// parts of the decoration an assignment above the user agent's origin
  /// sets.
  int _authorDecoration() {
    var bits = 0;
    for (var index = 0; index < _assignedProps.length; index++) {
      if (_assignedRanks[index] >> 8 == 0) continue;
      bits |= AuthorDecoration.bitOf(_assignedProps[index]);
    }
    return bits;
  }

  /// The order the matched rules' `!important` declarations are taken in,
  /// or `null` when it is theirs: important declarations turn the order of
  /// origins and of cascade layers around, so the user agent's beat the
  /// page's and an earlier layer's beat a later one's and the page's
  /// unlayered ones, as Primer's `@layer primer-css-base { [hidden]
  /// { display: none !important } }` beats an unlayered `.d-lg-flex
  /// { display: flex !important }` in Chrome. Specificity and source order
  /// keep their direction.
  List<int>? _importantOrder() {
    final keys = _matchKeys;
    if (keys.length < 2) return null;
    final group = keys.first >> 52;
    var mixed = false;
    for (final key in keys) {
      if (key >> 52 == group) continue;
      mixed = true;
      break;
    }
    if (!mixed) return null;
    int turned(int key) {
      if (key == _hintKey) return key;
      final origin = key >> 60;
      final layer = (key >> 52) & 0xFF;
      return ((15 - origin) << 60) |
          ((255 - layer) << 52) |
          (key & ((1 << 52) - 1));
    }

    final indices = [for (var index = 0; index < keys.length; index++) index];
    indices.sort((a, b) {
      final byKey = turned(keys[a]).compareTo(turned(keys[b]));
      return switch (byKey) {
        0 => a.compareTo(b),
        _ => byKey,
      };
    });
    return indices;
  }

  /// Where the `!important` assignments start in the assignments of the
  /// element last gathered: they come after all the others.
  var _importantFrom = 0;

  /// Whether an assignment of the element being styled is `revert` or
  /// `revert-layer`.
  var _rollsBack = false;

  /// A rule's place in the cascade for `revert` and `revert-layer`: the
  /// origin group (user agent or author) above the layer, so a bigger rank
  /// is a later layer or a later origin.
  static const int _authorTopRank = (1 << 8) | 255;

  static int _rankOf(int key) {
    if (key == _hintKey) return 1 << 8;
    final author = switch (key >> 60) {
      0 => 0,
      _ => 1,
    };
    return (author << 8) | ((key >> 52) & 0xFF);
  }

  /// Swaps every `revert` and `revert-layer` in the assignments for the value
  /// the cascade gives once the origin, or the layer, it came from is taken
  /// out.
  void _resolveRollbacks() {
    for (var index = 0; index < _assignedValues.length; index++) {
      final kind = _assignedValues[index].kind;
      if (kind != ValueKind.revert && kind != ValueKind.revertLayer) continue;
      _assignedValues[index] = _rolledBack(index);
    }
  }

  /// The value of the assignment the cascade would use for the property of
  /// [index] with the declarations at or above its origin, or at or above its
  /// layer, left out; `unset` when nothing lower sets the property.
  CssValue _rolledBack(int index) {
    final prop = _assignedProps[index];
    final rank = _assignedRanks[index];
    final wholeOrigin = _assignedValues[index].kind == ValueKind.revert;
    for (var at = _assignedProps.length - 1; at >= 0; at--) {
      if (at == index || _assignedProps[at] != prop) continue;
      final other = _assignedRanks[at];
      final lower = switch (wholeOrigin) {
        true => other >> 8 < rank >> 8,
        false => other < rank,
      };
      if (!lower) continue;
      final value = _assignedValues[at];
      return switch (value.kind) {
        ValueKind.revert || ValueKind.revertLayer => _rolledBack(at),
        _ => value,
      };
    }
    return CssValue.unsetKeyword;
  }

  /// Turns the flow-relative assignments to the sides and axes the
  /// element's writing mode and direction give them, as the last
  /// `writing-mode` and `direction` assigned, or else [parent]'s, say.
  void _placeLogical(ComputedStyle parent) {
    if (_assignedLogical.isEmpty) return;
    var mode = parent.writingMode;
    var direction = parent.keywordOf(Prop.direction);
    for (var index = 0; index < _assignedProps.length; index++) {
      final prop = _assignedProps[index];
      if (prop != Prop.writingMode && prop != Prop.direction) continue;
      var value = _assignedValues[index];
      final rolls =
          value.kind == ValueKind.revert || value.kind == ValueKind.revertLayer;
      if (rolls) value = _rolledBack(index);
      final keyword = switch (value.kind) {
        ValueKind.keyword => value.number.toInt(),
        ValueKind.initial => switch (prop) {
          Prop.writingMode => Kw.horizontalTb,
          _ => Kw.ltr,
        },
        _ => parent.keywordOf(prop),
      };
      switch (prop) {
        case Prop.writingMode:
          mode = keyword;
        case _:
          direction = keyword;
      }
    }
    final rtl = direction == Kw.rtl;
    if (mode == Kw.horizontalTb && !rtl) return;
    for (final index in _assignedLogical) {
      _assignedProps[index] = LogicalSides.physical(
        _assignedProps[index],
        mode,
        rtl: rtl,
      );
    }
  }

  /// The longhands [declaration] sets once its `var()`s resolved to
  /// [substituted], parsed once for each text it resolves to.
  List<LonghandValue>? _expand(Declaration declaration, String substituted) {
    final known = _expansions[declaration] ??= {};
    if (known.containsKey(substituted)) return known[substituted];
    if (_expansionCount >= _expansionLimit) {
      _expansions.clear();
      _expansionCount = 0;
    }
    _expansionCount++;
    return (_expansions[declaration] ??= {})[substituted] = parser
        .expandResolved(declaration.name, substituted);
  }

  final Map<Declaration, Map<String, List<LonghandValue>?>> _expansions = {};
  var _expansionCount = 0;
  static const int _expansionLimit = 8192;

  /// Replaces `var(--name, fallback)` in [text]; `null` when a variable has
  /// no value and no fallback.
  String? _substitute(
    String text,
    String? Function(int atom) lookup,
    int depth,
  ) {
    final withVars = _replaceVars(text, lookup, depth);
    final replaced = switch (withVars) {
      final found? when EnvironmentVariables.usedIn(found) =>
        EnvironmentVariables.substitute(found),
      _ => withVars,
    };
    if (replaced != null && replaced.length > PageLimits.cssSubstitutedChars) {
      _stoppedBy(_substitutionStop);
      return null;
    }
    return replaced;
  }

  static const _substitutionStop = BudgetExceeded(
    'CSS substituted value',
    PageLimits.cssSubstitutedChars,
  );

  String? _replaceVars(
    String text,
    String? Function(int atom) lookup,
    int depth,
  ) {
    if (depth > 8) return null;
    var start = text.indexOf('var(');
    if (start < 0) return text;
    final output = StringBuffer();
    var cursor = 0;
    while (start >= 0) {
      output.write(text.substring(cursor, start));
      final close = _closingParen(text, start + 3);
      if (close < 0) return null;
      final inner = text.substring(start + 4, close);
      final comma = _topLevelComma(inner);
      final name = switch (comma < 0) {
        true => inner.trim(),
        false => inner.substring(0, comma).trim(),
      };
      final fallback = switch (comma < 0) {
        true => null,
        false => inner.substring(comma + 1).trim(),
      };
      final value = lookup(arena.atoms.intern(name));
      final replacement = switch (value) {
        final found? => _substitute(found, lookup, depth + 1),
        null => switch (fallback) {
          final text? => _substitute(text, lookup, depth + 1),
          null => null,
        },
      };
      if (replacement == null) return null;
      output.write(replacement);
      // The tokens of a reference and of what follows it stay apart, as
      // `var(--c)0` in a gradient stop is a colour and a position.
      final following = switch (close + 1 < text.length) {
        true => text.codeUnitAt(close + 1),
        false => 0x20,
      };
      final startsValue =
          (following >= 0x30 && following <= 0x39) ||
          (following >= 0x61 && following <= 0x7A) ||
          (following >= 0x41 && following <= 0x5A) ||
          following == 0x2E ||
          following == 0x23;
      if (startsValue && replacement.isNotEmpty) output.write(' ');
      // Stops a value of many references from piling up before it is judged.
      if (output.length > PageLimits.cssSubstitutedChars) {
        _stoppedBy(_substitutionStop);
        return null;
      }
      cursor = close + 1;
      start = text.indexOf('var(', cursor);
    }
    output.write(text.substring(cursor));
    return output.toString();
  }

  static int _closingParen(String text, int open) {
    var depth = 0;
    for (var index = open; index < text.length; index++) {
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

  static int _topLevelComma(String text) {
    var depth = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',':
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  void _gather(
    int node,
    int bloom,
    int chain, {
    int pseudoKind = PseudoElement.none,
    bool contentOnly = false,
  }) {
    _matchKeys.clear();
    _matchBlocks.clear();
    _gatherSerial++;
    final set = switch (pseudoKind) {
      PseudoElement.none => _index,
      _ => _html?.pseudoSet(pseudoKind, contentOnly) ?? _index,
    };
    final scope = switch (arena.shadow.isEmpty) {
      true => 0,
      false => arena.shadow.scopeOf(node),
    };
    matcher.hostRoot = switch (scope) {
      0 => DocumentArena.noNode,
      _ => scope,
    };
    _ownNode = DocumentArena.noNode;
    final byChain = chain != PathTrie.none && _chains != null;
    if (!byChain) _scanIndex(set.everything, node, bloom, scope);
    if (byChain) {
      _addChainMatches(set, node, bloom, chain);
      _scanIndex(set.volatile, node, bloom, scope);
    }
    if (!arena.shadow.isEmpty) {
      _html?.scanShadowRules(set.volatile, node, pseudoKind);
    }
    matcher.hostRoot = DocumentArena.noNode;
    if (pseudoKind == PseudoElement.none) {
      if (_hints.cssFor(arena, node) case final css?) {
        _matchKeys.add(_hintKey);
        _matchBlocks.add(_hintBlock(css));
      }
    }
    _sortMatches();
  }

  /// The rules of the generated boxes of [pseudoKind], or with
  /// [contentOnly] those of them that set `content`.
  RuleSet _pseudoSet(int pseudoKind, bool contentOnly) =>
      switch ((pseudoKind, contentOnly)) {
        (PseudoElement.before, true) => _beforeContent,
        (PseudoElement.after, true) => _afterContent,
        (PseudoElement.before, false) => _beforeIndex,
        (PseudoElement.after, false) => _afterIndex,
        (PseudoElement.marker, _) => _markerIndex,
        (PseudoElement.backdrop, _) => _backdropIndex,
        (PseudoElement.placeholder, _) => _placeholderIndex,
        (PseudoElement.selection, _) => _selectionIndex,
        (PseudoElement.firstLetter, _) => _firstLetterIndex,
        (PseudoElement.firstLine, _) => _firstLineIndex,
        (PseudoElement.sliderTrack, _) => _trackIndex,
        (PseudoElement.sliderThumb, _) => _thumbIndex,
        _ => _index,
      };

  /// Presentational hints sort after every user agent rule and before every
  /// author rule.
  static const int _hintKey = (1 << 60) - 1;

  /// The values of a drop-down select whose `appearance` is `base-select`
  /// sort after every other user agent rule and before presentational hints
  /// and author rules: they are Chrome's user-agent values for its
  /// customizable select.
  static const int _baseSelectKey = _hintKey - 1;

  /// Chrome's user-agent values for a drop-down select with `appearance:
  /// base-select`: the font, colour and spacing of its parent, a 1px border
  /// in the text colour with 0.5em corners, 0.25em of padding across its
  /// lines and 0.5em along them, a 0.5em gap before the picker icon, and a
  /// border box at least 24px each way.
  static const String _baseSelectCss =
      'color: inherit; background-color: transparent; '
      'border: 1px solid currentcolor; border-radius: 0.5em; '
      'padding-block: 0.25em; padding-inline: 0.5em; display: inline-flex; '
      'gap: 0.5em; font-family: inherit; font-size: inherit; '
      'font-weight: inherit; font-style: inherit; font-stretch: inherit; '
      'font-variant-caps: inherit; font-kerning: inherit; '
      'font-feature-settings: inherit; line-height: inherit; '
      'letter-spacing: inherit; word-spacing: inherit; white-space: inherit; '
      'text-shadow: inherit; cursor: inherit; text-align: start; '
      'min-inline-size: 24px; min-block-size: 24px; user-select: none';

  late final DeclarationBlock _baseSelectBlock = parser.parseInline(
    _baseSelectCss,
  );

  /// Adds Chrome's base-select values to the blocks the select [node]
  /// matched when it is a drop-down whose cascaded `appearance` is
  /// `base-select`, once.
  void _addBaseSelect(int node, DeclarationBlock? inline) {
    if (!_isDropDown(node) || !_cascadesBaseSelect(inline)) return;
    for (final block in _matchBlocks) {
      if (identical(block, _baseSelectBlock)) return;
    }
    _matchKeys.add(_baseSelectKey);
    _matchBlocks.add(_baseSelectBlock);
    _sortMatches();
  }

  /// Whether the select [node] is a drop-down, not a list box: no
  /// `multiple` and a `size` of at most one.
  bool _isDropDown(int node) {
    if (arena.attribute(node, arena.atoms.intern('multiple')) != null) {
      return false;
    }
    final size = int.tryParse(
      arena.attribute(node, arena.atoms.intern('size')) ?? '',
    );
    return size == null || size <= 1;
  }

  /// Whether the blocks gathered and the style attribute [inline] give
  /// `appearance: base-select`: the last declaration of it, an important
  /// one over every other.
  bool _cascadesBaseSelect(DeclarationBlock? inline) {
    int? normal;
    int? important;
    void read(DeclarationBlock block) {
      for (final declaration in block.declarations) {
        if (declaration.prop != Prop.appearance) continue;
        final keyword = switch (declaration.value) {
          final CssValue value when value.kind == ValueKind.keyword =>
            value.number.toInt(),
          _ => -1,
        };
        switch (declaration.important) {
          case true:
            important = keyword;
          case false:
            normal = keyword;
        }
      }
    }

    for (final block in _matchBlocks) {
      read(block);
    }
    if (inline != null) read(inline);
    return (important ?? normal) == Kw.baseSelect;
  }

  DeclarationBlock _hintBlock(String css) {
    final cache = switch (sharedAtoms) {
      true => _hintsOfKind[arena.atoms] ??= {},
      false => _hintCache,
    };
    if (cache[css] case final cached?) return cached;
    if (cache.length >= _maxSharedHints) cache.clear();
    return cache[css] = parser.parseInline(css);
  }

  /// The hint blocks of the engines whose documents share an atom table,
  /// as the icons of an app do: each icon's `fill` and `stroke` were parsed
  /// again for each, a tenth of parsing one.
  static final Expando<Expando<Map<String, DeclarationBlock>>> _sharedHints =
      Expando();

  /// [_sharedHints] of this kind of document.
  late final Expando<Map<String, DeclarationBlock>> _hintsOfKind =
      _sharedHints[_shared] ??= Expando();
  static const int _maxSharedHints = 4096;

  /// `:host` rules of the shadow tree [node] hosts, and `::slotted()` rules
  /// of the tree that slots [node].
  void _scanShadowRules(RuleIndex index, int node, int pseudoKind) {
    if (pseudoKind != PseudoElement.none) return;
    final root = arena.shadow.rootOf(node);
    if (root != DocumentArena.noNode) {
      final rules = index.hostRules[root];
      if (rules != null) {
        matcher.hostRoot = root;
        for (final entry in rules) {
          if (!entry.active || !matcher.matches(entry.rule.selector, node)) {
            continue;
          }
          _matchKeys.add(entry.key);
          _matchBlocks.add(entry.rule.block);
        }
      }
    }
    if (index.partRules.isNotEmpty && arena.shadow.scopeOf(node) != 0) {
      _html?.parts.collect(index.partRules, node, (entry) {
        _matchKeys.add(entry.key);
        _matchBlocks.add(entry.rule.block);
      });
    }
    if (index.slottedRules.isEmpty) return;
    final slot = arena.shadow.slotOf(node);
    if (slot == DocumentArena.noNode) return;
    final slotScope = arena.shadow.scopeOf(slot);
    matcher.hostRoot = slotScope;
    for (final entry in index.slottedRules) {
      if (!entry.active || entry.scope != slotScope) continue;
      final selector = entry.rule.selector;
      if (!matcher.matches(selector, slot)) continue;
      final slotted = selector.slotted.any(
        (argument) => matcher.matches(argument, node),
      );
      if (!slotted) continue;
      _matchKeys.add(entry.key);
      _matchBlocks.add(entry.rule.block);
    }
  }

  /// Adds what the stable rules match for the chain of ancestors [chain]
  /// ends in, working it out from [node] the first time the chain is seen.
  void _addChainMatches(RuleSet set, int node, int bloom, int chain) {
    final known = set.matchesOf(chain);
    if (known != null) {
      _matchKeys.addAll(known.keys);
      _matchBlocks.addAll(known.blocks);
      return;
    }
    stats.chainScans++;
    _scanIndex(set.stable, node, bloom, 0);
    _sortMatches();
    set.remember(
      chain,
      ChainMatches(
        List<int>.of(_matchKeys, growable: false),
        List<DeclarationBlock>.of(_matchBlocks, growable: false),
      ),
    );
  }

  void _scanIndex(RuleIndex index, int node, int bloom, int scope) {
    if (index.length == 0) return;
    final idAtom = arena.idAtom[node];
    if (idAtom != 0) {
      _scan(index.byId[idAtom], node, bloom, scope);
    }
    final classEnd = arena.classStart[node] + arena.classCount[node];
    for (var at = arena.classStart[node]; at < classEnd; at++) {
      _scan(index.byClass[arena.classPool[at]], node, bloom, scope);
    }
    _scan(index.byTag[arena.tagAtom[node]], node, bloom, scope);
    final attributeMask = index.attributeMask;
    if (attributeMask != 0) {
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final name = arena.attrName[slot];
        if (attributeMask & RuleIndex.attributeBit(name) != 0) {
          _scanAttribute(
            index.byAttribute[name],
            name,
            slot,
            node,
            bloom,
            scope,
          );
        }
        slot = arena.attrNext[slot];
      }
    }
    final states = arena.stateFlags[node] & index.stateMask;
    if (states != 0) {
      for (final bit in _stateBits) {
        if (states & bit != 0) _scan(index.byState[bit], node, bloom, scope);
      }
    }
    final parentRules = index.byParent;
    if (!parentRules.isEmpty) _scanByParent(parentRules, node, bloom, scope);
    _scan(index.universal, node, bloom, scope);
  }

  /// The rules filed under a name of [node]'s parent.
  void _scanByParent(ParentBuckets buckets, int node, int bloom, int scope) {
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode || !arena.isElement(parent)) return;
    final idAtom = arena.idAtom[parent];
    if (idAtom != 0) _scan(buckets.byId[idAtom], node, bloom, scope);
    final classEnd = arena.classStart[parent] + arena.classCount[parent];
    for (var at = arena.classStart[parent]; at < classEnd; at++) {
      _scan(buckets.byClass[arena.classPool[at]], node, bloom, scope);
    }
    _scan(buckets.byTag[arena.tagAtom[parent]], node, bloom, scope);
    final attributeMask = buckets.attributeMask;
    if (attributeMask == 0) return;
    var slot = arena.firstAttr[parent];
    while (slot != DocumentArena.noNode) {
      final name = arena.attrName[slot];
      if (attributeMask & RuleIndex.attributeBit(name) != 0) {
        _scan(buckets.byAttribute[name], node, bloom, scope);
      }
      slot = arena.attrNext[slot];
    }
  }

  static const List<int> _stateBits = [
    StateFlags.hover,
    StateFlags.active,
    StateFlags.focus,
    StateFlags.focusWithin,
    StateFlags.focusVisible,
    StateFlags.fullscreen,
    StateFlags.topLayer,
  ];

  void _readOwnBloom(int node) {
    var low = Bloom.low(arena.tagAtom[node]);
    var high = Bloom.high(arena.tagAtom[node]);
    final idAtom = arena.idAtom[node];
    if (idAtom != 0) {
      low |= Bloom.low(idAtom);
      high |= Bloom.high(idAtom);
    }
    final classEnd = arena.classStart[node] + arena.classCount[node];
    for (var at = arena.classStart[node]; at < classEnd; at++) {
      low |= Bloom.low(arena.classPool[at]);
      high |= Bloom.high(arena.classPool[at]);
    }
    _ownLow = low;
    _ownHigh = high;
    _ownNode = node;
  }

  void _scan(List<IndexedRule>? rules, int node, int bloom, int scope) {
    if (rules == null) return;
    if (_ownNode != node) _readOwnBloom(node);
    for (final entry in rules) {
      _consider(entry, node, bloom, scope);
    }
  }

  /// [_scan] for the rules filed under the attribute [name], which [node]
  /// carries in [slot]: only those whose test of that attribute passes for
  /// its value are tried.
  void _scanAttribute(
    List<IndexedRule>? rules,
    int name,
    int slot,
    int node,
    int bloom,
    int scope,
  ) {
    if (rules == null) return;
    final picked = switch (rules.length < AttributeBucketMemo.minEntries) {
      true => null,
      false => AttributeBucketMemo.pickedFor(
        rules,
        name,
        arena.attributeAt(slot),
        matcher,
      ),
    };
    if (picked == null) {
      _scan(rules, node, bloom, scope);
      return;
    }
    if (_ownNode != node) _readOwnBloom(node);
    for (final index in picked) {
      _consider(rules[index], node, bloom, scope);
    }
  }

  /// Adds the match of [entry] on [node], if it matches.
  void _consider(IndexedRule entry, int node, int bloom, int scope) {
    // User agent rules (origin 0) reach every tree.
    if (!entry.active || (entry.scope != scope && entry.origin != 0)) {
      return;
    }
    if (entry.subjectLow & ~_ownLow != 0 ||
        entry.subjectHigh & ~_ownHigh != 0) {
      return;
    }
    if (entry.multiBucket) {
      if (entry.lastGather == _gatherSerial) return;
      entry.lastGather = _gatherSerial;
    }
    stats.candidates++;
    final selector = entry.rule.selector;
    final needsAncestors = selector.needsAncestors;
    if (needsAncestors) {
      stats.ancestorChecked++;
      if (!_ancestorsMayMatch(selector.ancestorSlots, bloom)) {
        stats.bloomRejected++;
        return;
      }
    }
    stats.fullMatches++;
    if (needsAncestors) stats.fullMatchesWithAncestors++;
    if (!_ruleMatches(entry.rule, node)) return;
    stats.matched++;
    if (needsAncestors) stats.matchedWithAncestors++;
    _matchKeys.add(entry.key);
    _matchBlocks.add(entry.rule.block);
  }

  bool _ruleMatches(StyleRule rule, int node) {
    final selected = switch (rule.scope) {
      final scope? => _scopeRules.matches(scope, rule.selector, node),
      null => matcher.matches(rule.selector, node),
    };
    if (!selected) return false;
    if (rule.container.isEmpty) return true;
    return _html?.containers.holds(rule.container, node) ?? false;
  }

  void _sortMatches() {
    for (var index = 1; index < _matchKeys.length; index++) {
      final key = _matchKeys[index];
      final block = _matchBlocks[index];
      var cursor = index - 1;
      while (cursor >= 0 && _matchKeys[cursor] > key) {
        _matchKeys[cursor + 1] = _matchKeys[cursor];
        _matchBlocks[cursor + 1] = _matchBlocks[cursor];
        cursor--;
      }
      _matchKeys[cursor + 1] = key;
      _matchBlocks[cursor + 1] = block;
    }
  }
}

/// The state of a rule index built a slice at a time.
/// What a footprint is worked out from: the atoms and how many they were,
/// the mode, and the author sheets by identity, the user-agent ones being
/// the process's.
final class _FootprintKey {
  _FootprintKey(
    this.userAgent,
    this.atoms,
    this.atomCount,
    this.quirks,
    this.optgroup,
    this.sheets,
  );

  final SharedUserAgent userAgent;
  final AtomTable atoms;
  final int atomCount;
  final bool quirks;
  final int optgroup;
  final List<(StyleSheet, int)> sheets;

  @override
  bool operator ==(Object other) {
    if (other is! _FootprintKey) return false;
    if (!identical(userAgent, other.userAgent) ||
        !identical(atoms, other.atoms) ||
        atomCount != other.atomCount ||
        quirks != other.quirks ||
        optgroup != other.optgroup ||
        sheets.length != other.sheets.length) {
      return false;
    }
    for (var index = 0; index < sheets.length; index++) {
      final (sheet, scope) = sheets[index];
      final (otherSheet, otherScope) = other.sheets[index];
      if (!identical(sheet, otherSheet) || scope != otherScope) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    identityHashCode(atoms),
    atomCount,
    quirks,
    optgroup,
    Object.hashAll([
      for (final (sheet, scope) in sheets)
        Object.hash(identityHashCode(sheet), scope),
    ]),
  );
}

/// A rule index kept for other engines (see [StyleEngine._sharedIndexes]),
/// with the rules it holds and the footprint of its chains over [atoms]
/// atoms.
final class _SharedIndex {
  _SharedIndex(this.build, this.rules, this.footprint, this.atoms);

  final _IndexBuild build;
  final int rules;
  final ChainFootprint? footprint;
  final int atoms;

  /// What the engine that let the index go worked out from it for styling
  /// left for later, if it did.
  ({EstimateRisk risk, RuleReach before, RuleReach after})? reaches;

  /// The invalidation sets an engine over the index read, if one did.
  _KeptInvalidation? invalidation;
}

/// Invalidation sets kept with a rule index, with the sheets and rules
/// they were read from.
final class _KeptInvalidation {
  _KeptInvalidation(
    this.sets,
    this.sheets,
    this.scoped,
    this.rules,
    this.quirks,
  );

  final InvalidationSets sets;
  final Set<StyleSheet> sheets;
  final Set<StyleSheet> scoped;
  final int rules;
  final bool quirks;
}

/// The parsed sheets an index was built from, by identity, with what else
/// it was built for.
final class _SharedIndexKey {
  _SharedIndexKey(this.userAgent, this.quirks, this.optgroup, this.sheets);

  final SharedUserAgent userAgent;
  final bool quirks;
  final int optgroup;
  final List<(StyleSheet, int)> sheets;

  @override
  bool operator ==(Object other) {
    if (other is! _SharedIndexKey) return false;
    if (!identical(userAgent, other.userAgent) ||
        quirks != other.quirks ||
        optgroup != other.optgroup ||
        sheets.length != other.sheets.length) {
      return false;
    }
    for (var index = 0; index < sheets.length; index++) {
      final (sheet, scope) = sheets[index];
      final (otherSheet, otherScope) = other.sheets[index];
      if (!identical(sheet, otherSheet) || scope != otherScope) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    quirks,
    optgroup,
    Object.hashAll([
      for (final (sheet, scope) in sheets)
        Object.hash(identityHashCode(sheet), scope),
    ]),
  );
}

final class _IndexBuild {
  _IndexBuild(
    this.version,
    this.sheets,
    this.index,
    this.beforeIndex,
    this.afterIndex,
    this.beforeContent,
    this.afterContent,
    this.markerIndex,
    this.backdropIndex,
    this.placeholderIndex,
    this.selectionIndex,
    this.firstLetterIndex,
    this.firstLineIndex,
    this.trackIndex,
    this.thumbIndex,
  );

  final int version;
  final List<_AuthorSheet> sheets;
  final RuleSet index;
  final RuleSet beforeIndex;
  final RuleSet afterIndex;
  final RuleSet beforeContent;
  final RuleSet afterContent;
  final RuleSet markerIndex;
  final RuleSet backdropIndex;
  final RuleSet placeholderIndex;
  final RuleSet selectionIndex;
  final RuleSet firstLetterIndex;
  final RuleSet firstLineIndex;
  final RuleSet trackIndex;
  final RuleSet thumbIndex;

  /// Where each sheet's rules start in source order, given to the sheets
  /// once the index is done.
  final List<int> bases = [];
  final List<ComplexSelector> contexts = [];
  final List<CompoundSelector> hasBases = [];
  final List<CompoundSelector> siblingBases = [];
  var siblings = false;
  var relational = false;
  var relationalSiblings = false;
  var states = 0;

  /// The next sheet and rule to file.
  var sheet = 0;
  var rule = 0;
  final Stopwatch clock = Stopwatch();

  /// Every set of the build.
  List<RuleSet> get sets => [
    index,
    beforeIndex,
    afterIndex,
    beforeContent,
    afterContent,
    markerIndex,
    backdropIndex,
    placeholderIndex,
    selectionIndex,
    firstLetterIndex,
    firstLineIndex,
    trackIndex,
    thumbIndex,
  ];

  void add(StyleRule rule, int origin, [int scope = 0, int base = 0]) {
    switch (rule.selector.pseudoElement) {
      case PseudoElement.before:
        beforeIndex.add(rule, origin, scope, base);
        if (rule.block.setsContent) {
          beforeContent.add(rule, origin, scope, base);
        }
      case PseudoElement.after:
        afterIndex.add(rule, origin, scope, base);
        if (rule.block.setsContent) {
          afterContent.add(rule, origin, scope, base);
        }
      case PseudoElement.marker:
        markerIndex.add(rule, origin, scope, base);
      case PseudoElement.backdrop:
        backdropIndex.add(rule, origin, scope, base);
      case PseudoElement.placeholder:
        placeholderIndex.add(rule, origin, scope, base);
      case PseudoElement.selection:
        selectionIndex.add(rule, origin, scope, base);
      case PseudoElement.firstLetter:
        firstLetterIndex.add(rule, origin, scope, base);
      case PseudoElement.firstLine:
        firstLineIndex.add(rule, origin, scope, base);
      case PseudoElement.sliderTrack:
        trackIndex.add(rule, origin, scope, base);
      case PseudoElement.sliderThumb:
        thumbIndex.add(rule, origin, scope, base);
      default:
        index.add(rule, origin, scope, base);
    }
  }
}

/// What matching by chain keeps: the trie of the distinct chains of
/// elements, the signals of their elements, and the footprint of the rules
/// matched once per chain. [StyleEngine.svg] makes none, as each element of
/// a picture is matched faster on its own, so an app that styles only SVG
/// documents leaves this code out.
final class _Chains {
  _Chains(DocumentArena arena, SelectorMatcher matcher)
    : signals = ElementSignals(arena, matcher) {
    trie = PathTrie(arena, signals);
  }

  final ElementSignals signals;
  late final PathTrie trie;
  var ownAtomMask = Uint8List(0);
  var ancestorAtomMask = Uint8List(0);

  /// The footprint of the index in use and the atoms there were then.
  ChainFootprint? footprint;
  var footprintAtoms = 0;

  /// Footprints of the shared user-agent sheets and the same parsed author
  /// sheets over the same atoms, which come out alike: a chat's messages,
  /// each a document styled by one sheet, worked each out again.
  static final Map<_FootprintKey, ChainFootprint> footprints = {};
  static const keptFootprints = 16;

  /// A new rule set, split for matching by chain.
  RuleSet ruleSet(int optgroup) => RuleSet(optgroupTag: optgroup);
}

/// What only an HTML page's engine does. [StyleEngine.svg] makes none, so
/// an app that styles only SVG documents never reaches it, nor the engine
/// methods only it calls.
final class _HtmlParts {
  _HtmlParts(this._engine);

  final StyleEngine _engine;

  late final ContainerQueries containers = ContainerQueries(
    _engine.arena,
    _engine.styleOf,
    () => _engine._environment,
  );
  late final CounterPass counters = CounterPass(
    _engine.arena,
    _engine.styleOf,
    _engine._contentText,
    waiting: _engine._isUnstyled,
    marker: _engine._countMarker,
  );
  late final PartMatcher parts = PartMatcher(_engine.arena, _engine.matcher);

  /// The `:has()` and sibling prefixes elements matched, whose answers
  /// flipping restyles what is below or after them, and the bases of the
  /// rules a change to an element itself or to what it holds can reach: a
  /// page changes as scripts run, a standalone picture never does.
  late final RelationContexts contexts = RelationContexts(
    _engine.arena,
    _engine.matcher,
  );
  late final CandidateFilter hasCandidates = CandidateFilter(
    _engine.arena,
    _engine.matcher,
  );
  late final CandidateFilter siblingCandidates = CandidateFilter(
    _engine.arena,
    _engine.matcher,
  );

  /// Tracks [prefixes], and the bases [hasBases] and [siblingBases].
  void resetRelations(
    List<ComplexSelector> prefixes,
    List<CompoundSelector> hasBases,
    List<CompoundSelector> siblingBases,
  ) {
    contexts.reset(prefixes);
    hasCandidates.reset(hasBases);
    siblingCandidates.reset(siblingBases);
  }

  /// Records the prefixes [node] matches; whether they changed.
  bool contextChanged(int node, Int32List words, int bloom) =>
      !contexts.isEmpty && contexts.update(node, words, bloom);

  /// Takes the container queries of the author sheets; returns whether any
  /// of their rules uses counters.
  bool reset() {
    final sheets = _engine._authorSheets;
    containers.reset([for (final scoped in sheets) ...scoped.sheet.rules]);
    return sheets.any(
      (scoped) =>
          scoped.sheet.rules.any((rule) => _engine._blockCounts(rule.block)),
    );
  }

  /// Styles [node], which waits unstyled, and the ancestors that wait with
  /// it.
  void styleOnDemand(int node) => _engine._styleOnDemand(node);

  /// The hints of an HTML page's attributes.
  PresentationalHints hints(AtomTable atoms) => PresentationalHints(atoms);

  /// Adds Chrome's base-select values for a drop-down select.
  void addBaseSelect(int node, DeclarationBlock? inline) =>
      _engine._addBaseSelect(node, inline);

  /// The `:host`, `::slotted()` and `::part()` rules of shadow trees.
  void scanShadowRules(RuleIndex index, int node, int pseudoKind) =>
      _engine._scanShadowRules(index, node, pseudoKind);

  /// One axis of a background or mask position laid over the other.
  double mergedPosition(int prop, double atom) =>
      _engine._mergedPosition(prop, atom);

  /// Marks [node] and what it holds as waiting to be styled.
  void markUnstyled(int node) => _engine._markUnstyled(node, makeBoxes: true);

  /// Leaves [node] for when it is read, when the first pass may.
  bool defer(int node, _Mode mode, int tag, int bloom, int parentChain) =>
      _engine._defer(node, mode, tag, bloom, parentChain);

  /// Keeps the generated boxes of [node] in step with the rules that match
  /// it now.
  void syncBoxes(
    int node,
    int styleId,
    int bloom,
    int chain, {
    bool mayCreate = true,
  }) {
    final engine = _engine;
    if (engine._mayHaveBeforeAfter(node)) {
      engine._syncPseudo(node, styleId, bloom, chain, mayCreate: mayCreate);
    }
    if (engine._hasMarkers) engine._syncMarker(node, styleId, bloom, chain);
    if (engine._hasBackdrops) {
      engine._syncBackdrop(node, styleId, bloom, chain);
    }
    if (engine._hasPlaceholders) {
      engine._syncPlaceholder(node, styleId, bloom, chain);
    }
    if (engine._hasSelections) {
      engine._syncSelection(node, styleId, bloom, chain);
    }
    if (engine._hasSliderParts) {
      engine._syncSliderParts(node, styleId, bloom, chain);
    }
    if (engine._hasFirstLines || engine._firstLines.isNotEmpty) {
      engine._syncFirstLine(node, styleId, bloom, chain);
    }
  }

  /// Notes whether [node], styled on demand, sets or shows a counter.
  void noteCounts(int node, int styleId) {
    final engine = _engine;
    if (!engine._usesCounters || engine._countsOnDemand) return;
    engine._countsOnDemand =
        StyleEngine._counts(engine.pool[styleId]) ||
        engine._countedPseudo(node);
  }

  /// Runs the counters when a rule uses them; returns whether a box changed.
  bool runCounters() => _engine._usesCounters && counters.run();

  bool get syncsFirstLetters => _engine._syncsFirstLetters;

  void syncFirstLetter(int node, int styleId, int bloom, int chain) =>
      _engine._syncFirstLetter(node, styleId, bloom, chain);

  List<int> flushHeldBoxes() => _engine._flushHeldBoxes();

  void clampLines() => _engine._clampLines();

  void useAnchorFallbacks(ComputedStyle parent, double fontSize, double root) =>
      _engine._useAnchorFallbacks(parent, fontSize, root);

  /// The values animations set on [node]; see [StyleEngine._animated].
  DeclarationBlock? animated(
    int node,
    int parentStyleId,
    int bloom,
    int chain,
  ) => _engine._animated(node, parentStyleId, bloom, chain);

  /// Notes whether [node]'s style took a value of its parent's with
  /// `inherit`, which a restyle of the parent then owes it.
  void noteReadsParent(int node, bool reads) =>
      _engine._noteReadsParent(node, reads);

  /// The rules of the generated boxes of [pseudoKind].
  RuleSet pseudoSet(int pseudoKind, bool contentOnly) =>
      _engine._pseudoSet(pseudoKind, contentOnly);

  /// [StyleEngine.resolveAll] of a page.
  void resolveAll() => _engine._htmlResolveAll();

  /// [StyleEngine.customScopeOf] of a page.
  Map<int, String> customScopeOf(int node) => _engine._htmlCustomScopeOf(node);

  /// [StyleEngine.instanceStyle] of a page.
  (int, Map<int, String>) instanceStyle(
    int node,
    int parentStyleId,
    Map<int, String> parentScope,
  ) => _engine._htmlInstanceStyle(node, parentStyleId, parentScope);
}
