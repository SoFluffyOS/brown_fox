import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/animation/animation_engine.dart';
import 'package:fluffy_render/src/document/layout_tally.dart';
import 'package:fluffy_render/src/document/sheet_texts.dart';
import 'package:fluffy_render/src/document/style_reach.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/foundation.dart';

/// A document from parse to layout: the arena, its style engine and its
/// layout engine, reloaded and re-laid-out as the source or the viewport
/// changes.
final class FluffyDocument extends ChangeNotifier {
  FluffyDocument({
    FontResolver? fonts,
    ReplacedSizes? replacedSizes,
    MediaEnvironment environment = const MediaEnvironment(),
    this.styleOnDemand = true,
    int capacity = 1024,
    AtomTable? atoms,
    StylePool? stylePool,
    TextStyleBuilder? textStyles,
    SheetTexts? sheetTexts,
  }) : _textStyles = textStyles,
       _sheetTexts = sheetTexts ?? SheetTexts(keep: SheetCache.shared.kept),
       _sharedAtoms = atoms != null,
       arena = DocumentArena(atoms ?? documentAtoms(), capacity: capacity),
       _stylePool = stylePool,
       fonts = fonts ?? FontResolver(),
       _replacedSizes = replacedSizes,
       _environment = environment {
    _create();
  }

  final FontResolver fonts;

  /// Whether elements below the top of a page are styled as layout, script
  /// or idle time reaches them, rather than all at once (see
  /// [StyleEngine.styleOnDemand]).
  final bool styleOnDemand;
  final ReplacedSizes? _replacedSizes;

  /// The computed styles this document shares with others made over the
  /// same atom table, or `null` for a pool of its own.
  final StylePool? _stylePool;

  /// Whether the atom table was given, and so may be other documents' too.
  final bool _sharedAtoms;

  /// The text styles this document shares with others over the same atoms,
  /// style pool and fonts, whose computed styles are the same objects, or
  /// `null` for its own.
  final TextStyleBuilder? _textStyles;
  MediaEnvironment _environment;

  /// The nodes of the document; [FluffyDocument.new]'s `capacity` is how
  /// many it has room for before it grows, so a small page starts small.
  final DocumentArena arena;
  late StyleEngine styles;
  late LayoutEngine layout;
  HtmlParseResult? parsed;

  /// The script engine, if the host attached one.
  ScriptHost? scripts;

  /// Attaches [scripts] for an event about to be dispatched on a page that
  /// starts without them, and returns them, or `null` when the event
  /// reaches no inline handler: a page whose only script is an input
  /// handler builds its engine on the first event that needs it.
  ScriptHost? Function(DomEvent event)? scriptsForEvent;

  /// Extra author stylesheets added after the document's own, such as linked
  /// files the host resolved.
  final List<String> extraSheets = [];

  /// `<style>` elements the page's Content-Security-Policy refused, which
  /// style nothing.
  final Set<int> refusedStyles = {};

  /// Whether a `style` attribute holding a text applies, as the page's
  /// Content-Security-Policy decides; unset, every one does. It holds for
  /// every document parsed here.
  bool Function(int node, String text)? get styleAttributeJudge =>
      _styleAttributeJudge;

  set styleAttributeJudge(bool Function(int node, String text)? judge) {
    _styleAttributeJudge = judge;
    styles.styleAttributes.judge = judge;
  }

  bool Function(int node, String text)? _styleAttributeJudge;

  /// Adopted stylesheets of shadow roots, by root node.
  final Map<int, List<String>> extraScopedSheets = {};

  /// The `@font-face` rules of the sheets read so far.
  final List<FontFaceRule> fontFaces = [];

  var _laidOut = false;

  /// The device scale the page was last laid out at.
  var _laidOutScale = 1.0;

  var _hasParsed = false;

  /// Time spent in the cascade and in layout since the document was parsed,
  /// in microseconds, for load traces.
  int styleMicros = 0;
  int layoutMicros = 0;

  /// The layout passes counted in [layoutMicros], by what asked for them.
  final LayoutTally layoutTally = LayoutTally();

  /// What asks for the pump running now, when not the view.
  LayoutTrigger? _pumpTrigger;

  ({int laidOut, int reused, int styled}) get _layoutMark => (
    laidOut: layout.blocksLaidOut,
    reused: layout.blocksReused,
    styled: styles.onDemandMicros,
  );

  /// Adds the layout [clock] timed since [mark] to [layoutMicros] and
  /// [layoutTally]. Elements layout styled as it reached them are style
  /// work, as Chrome counts a style recalc forced by layout as style: that
  /// time goes to [styleMicros].
  void _countLayout(
    LayoutTrigger trigger,
    Stopwatch clock,
    ({int laidOut, int reused, int styled}) mark,
  ) {
    final styled = styles.onDemandMicros - mark.styled;
    styleMicros += styled;
    final micros = clock.elapsedMicroseconds - styled;
    layoutMicros += micros;
    layoutTally.record(
      trigger,
      micros: micros,
      laidOut: layout.blocksLaidOut - mark.laidOut,
      reused: layout.blocksReused - mark.reused,
    );
  }

  /// How many times the page was painted.
  int paintCount = 0;

  /// Called when the page is painted the first time after it was parsed.
  void Function()? onFirstPaint;

  /// CSS transitions and animations of the loaded page.
  late AnimationEngine animations;

  /// Told when a budget stops work of the page: a style sheet cut short, a
  /// value that grew past its limit, a layout pass that laid out too much.
  BudgetReporter? onBudget;

  void _reportBudget(BudgetExceeded exceeded) => onBudget?.call(exceeded);

  void _create() {
    styles =
        StyleEngine(
            arena,
            environment: _environment,
            pool: _stylePool,
            sharedAtoms: _sharedAtoms,
          )
          ..styleOnDemand = styleOnDemand
          ..onBudget = _reportBudget
          ..styleAttributes.judge = _styleAttributeJudge;
    animations = AnimationEngine(this);
    // A geometry read before the first frame lays out at the size the page
    // will be shown at: at the engine's default size it restyled the whole
    // page for that size, and again for the real one at the first frame.
    layout =
        LayoutEngine(
            arena: arena,
            styles: styles,
            fonts: fonts,
            replacedSizes: _replacedSizes,
            text: _textStyles,
          )
          ..viewportWidth = _environment.width
          ..viewportHeight = _environment.height
          ..onBudget = _reportBudget
          // Drawing may find a line count worked out in Dart wrong; the
          // view lays out again once the frame is done.
          ..onLayoutStale = () => scheduleMicrotask(notifyChanged);
    layout.onScrolled = _timelinesScrolled;
    styles
      ..zeroAdvance = layout.text.zeroAdvance
      ..xHeight = layout.text.xHeight
      ..normalLineHeight = (style) =>
          layout.text.freshBoxes.normalLineHeight(style);
    _chFonts = fonts.version;
  }

  /// The version of the fonts `ch` lengths were measured in.
  var _chFonts = 0;

  /// Restyles every element when the fonts changed under styles that
  /// measured `ch` in them: a web font that arrived has another `0`.
  void _remeasureCh() {
    if (_chFonts == fonts.version) return;
    _chFonts = fonts.version;
    styles.remeasureZeroAdvance();
  }

  /// A scroll moved what animations on scroll timelines show: values only
  /// painting shows repaint; others restyle at the next pump, which lays
  /// nothing out unless they change what layout reads.
  void _timelinesScrolled() {
    if (!animations.hasScrollDriven) return;
    if (animations.scrolled()) notifyChanged();
  }

  /// Replaces the document with [source] without styling it, so a host can
  /// see which files the page needs before the cascade runs.
  void parse(SourceText source) {
    _replace(() {
      final result = HtmlParser(arena).parse(source);
      arena.shadow.adoptDeclarative(0);
      return result;
    });
  }

  /// Shows [source], markup that shares a beginning with the markup the
  /// document was parsed from, as a reply streamed into the page grows at
  /// its end, without parsing, styling and laying out again what did not
  /// change. Returns the first node made again, or
  /// [DocumentArena.noNode] when the document must be parsed whole
  /// ([parse]): the change reaches the head, or script, style or an
  /// animation made what the tree holds more than its markup.
  ///
  /// The children of the body that end before the change keep their nodes,
  /// styles, boxes and paragraphs ([TailCut]). The rest are dropped from
  /// the end of the arena ([DocumentArena.truncate]), which stays linear,
  /// what the engines kept of them is forgotten, and the parse goes on from
  /// the first of them, the nodes it makes taking their indices. The next
  /// [pump] styles and lays out those alone, with the boxes that hold them.
  int reparseTail(SourceText source) {
    final result = parsed;
    if (result == null || !animations.isEmpty) return DocumentArena.noNode;
    final before = arena.sourceOf(result.bufferId);
    if (before == null) return DocumentArena.noNode;
    final cut = TailCut.find(arena, result.root, before, source);
    if (cut == DocumentArena.noNode) return DocumentArena.noNode;
    final parent = arena.parentIdx[cut];
    final open = <int>[
      for (
        var node = parent;
        node != DocumentArena.noNode;
        node = arena.parentIdx[node]
      )
        node,
    ].reversed.toList();
    final offset = arena.sourceStart[cut];
    _replaceTail(result, cut, () {
      arena
        ..truncate(cut)
        ..replaceSource(result.bufferId, source);
      return (HtmlParser(arena)..resume(
            source,
            buffer: result.bufferId,
            offset: offset,
            open: open,
          ))
          .finish();
    });
    return cut;
  }

  /// Replaces the document with [text] built by [builder], a document in
  /// a format other than HTML, without styling it, as [parse] does with
  /// markup.
  void build(DocumentBuilder builder, String text) {
    _replace(() => builder.build(arena, text));
  }

  /// Shows [text] in place of the text [builder] built the document from,
  /// as [reparseTail] does for markup: the nodes before the first that
  /// [builder] makes again keep their styles, boxes and paragraphs, and the
  /// next [pump] styles and lays out the rest. Returns the first node made
  /// again, or [DocumentArena.noNode] when the document must be built
  /// whole ([build]).
  int rebuildTail(DocumentBuilder builder, String text) {
    final result = parsed;
    if (result == null || !animations.isEmpty) return DocumentArena.noNode;
    lastPatch = null;
    if (builder case final PatchingBuilder patching) {
      final changed = patching.patch(arena, text);
      if (changed != null) {
        lastPatch = changed;
        return _patched(changed);
      }
    }
    final cut = builder.prepareUpdate(arena, text);
    if (cut == DocumentArena.noNode) return DocumentArena.noNode;
    _replaceTail(result, cut, () => builder.buildTail(arena));
    return cut;
  }

  /// The text nodes the last [rebuildTail] changed in place, when its
  /// builder kept every node; `null` when it made nodes again.
  List<int>? lastPatch;

  /// Flags the text nodes a builder changed in place to be laid out again,
  /// with what holds them; returns the first, or the arena's length when
  /// none changed.
  int _patched(List<int> changed) {
    var first = arena.length;
    for (final node in changed) {
      if (node < first) first = node;
      arena.markDirty(node, DirtyFlags.all);
      final parent = arena.parentIdx[node];
      if (parent != DocumentArena.noNode) {
        arena.markDirty(parent, DirtyFlags.all);
      }
    }
    return first;
  }

  /// Drops what the engines kept of the nodes from [cut] on, lets [build]
  /// drop the nodes and make the new ones, and flags what they reach.
  void _replaceTail(
    HtmlParseResult result,
    int cut,
    HtmlParseResult Function() build,
  ) {
    final hadSheets = _sheetElements(result.root).any((node) => node >= cut);
    final parent = arena.parentIdx[cut];
    final previous = arena.prevSiblingIdx[cut];
    styles.forgetFrom(cut);
    layout.forgetFrom(cut);
    refusedStyles.removeWhere((node) => node >= cut);
    final tail = build();
    parsed = HtmlParseResult(
      root: result.root,
      bufferId: result.bufferId,
      styleNodes: [
        for (final node in result.styleNodes)
          if (node < cut) node,
        ...tail.styleNodes,
      ],
      scriptNodes: [
        for (final node in result.scriptNodes)
          if (node < cut) node,
        ...tail.scriptNodes,
      ],
      linkNodes: [
        for (final node in result.linkNodes)
          if (node < cut) node,
        ...tail.linkNodes,
      ],
      quirksMode: result.quirksMode,
    );
    // The new nodes are styled and laid out with what holds them; the one
    // before them restyles alone, for selectors such as `:last-child`.
    for (var node = cut; node < arena.length; node++) {
      if (arena.parentIdx[node] == parent) {
        arena.markDirty(node, DirtyFlags.all);
      }
    }
    if (parent != DocumentArena.noNode) {
      arena.markDirty(parent, DirtyFlags.layout | DirtyFlags.paint);
    }
    if (previous != DocumentArena.noNode && arena.isElement(previous)) {
      arena.markDirty(previous, DirtyFlags.ownStyle);
    }
    final hasSheets = tail.styleNodes.isNotEmpty || tail.linkNodes.isNotEmpty;
    if (hadSheets || hasSheets) reloadStyles();
  }

  /// Replaces the document with [source] parsed as far as the first script
  /// the parser waits for, without styling it, as [parse] does with all of
  /// it; the parse returned adds the rest as the scripts run. A page without
  /// such a script is parsed whole here.
  SlicedHtml beginParse(SourceText source) {
    late SlicedHtml sliced;
    _replace(() {
      sliced = SlicedHtml(arena, source)..advance();
      if (sliced.isComplete) arena.shadow.adoptDeclarative(0);
      return sliced.result;
    });
    return sliced;
  }

  /// Replaces the document with one parsed on a worker isolate, without
  /// styling it, as [parse] does with markup at hand.
  void adoptParsed(ParsedHtml page) {
    _replace(() {
      final result = page.adoptInto(arena);
      if (page.hasDeclarativeShadow) arena.shadow.adoptDeclarative(0);
      return result;
    });
  }

  /// Replaces the document with an empty one that a parse running while
  /// the page downloads fills, without styling it, as [parse] does with
  /// markup at hand. The chunks of that parse go to what it returns.
  StreamedHtml beginStream({required bool quirksMode}) {
    late StreamedHtml streamed;
    _replace(() {
      streamed = StreamedHtml(arena, quirksMode: quirksMode);
      return streamed.result;
    });
    return streamed;
  }

  void _replace(HtmlParseResult Function() build) {
    // A new document already has engines for an empty arena.
    if (_hasParsed) layout.dispose();
    arena.reset();
    parsed = build();
    _sheetReads = null;
    _sheetsRead = 0;
    if (_hasParsed) _create();
    _hasParsed = true;
    _laidOut = false;
    _viewLaidOut = false;
    styleMicros = 0;
    layoutMicros = 0;
    layoutTally.reset();
    paintCount = 0;
  }

  /// Reads the sheets of a parsed document and styles every element.
  void applyStyles() {
    final clock = Stopwatch()..start();
    _applySheets();
    styles.resolveAll();
    if (animations.afterStyle()) styles.resolveDirty();
    styleMicros += clock.elapsedMicroseconds;
  }

  /// The sheet reads of a sliced cascade under way, in cascade order, and
  /// how many of them ran; `null` outside one.
  List<void Function()>? _sheetReads;
  var _sheetsRead = 0;

  /// Styles the parsed document a slice of time at a time, as [applyStyles]
  /// does at once: the calls read the sheets, at least one a call and more
  /// while [budget] lasts, then file their rules and style elements in
  /// document order until [budget] is used. Returns whether every element
  /// is styled, so a host can yield to input between calls. Read in one
  /// call, github.com's 39 sheets held a load's first slice 250 ms.
  bool applyStylesSlice(Duration budget) {
    final clock = Stopwatch()..start();
    final reads = _sheetReads ??= _sheetReadsInOrder();
    while (_sheetsRead < reads.length) {
      reads[_sheetsRead++]();
      final readsLeft = _sheetsRead < reads.length;
      if (readsLeft && clock.elapsed >= budget) {
        styleMicros += clock.elapsedMicroseconds;
        return false;
      }
    }
    final left = budget - clock.elapsed;
    // The rule index is filed over slices too, as a shown page's restyle
    // files it.
    final done = styles.restyleSlice(switch (left.isNegative) {
      true => Duration.zero,
      false => left,
    });
    if (done) {
      _sheetReads = null;
      _sheetsRead = 0;
      if (animations.afterStyle()) styles.resolveDirty();
    }
    styleMicros += clock.elapsedMicroseconds;
    return done;
  }

  /// Replaces the document with [source] and styles it.
  void load(SourceText source) {
    parse(source);
    applyStyles();
  }

  /// Notes that the page was painted; the render object calls it.
  void markPainted() {
    paintCount++;
    if (paintCount != 1) return;
    onFirstPaint?.call();
  }

  /// Convenience for [load] over a string.
  void loadString(String html) => load(StringSourceText(html));

  /// Reads a stylesheet the document links or imports, by its `href` or
  /// `@import` URL. Return `null` to skip it.
  String? Function(String href)? resolveStyleSheet;

  /// Every stylesheet `href` read so far, so a host can watch those files.
  final Set<String> dependencies = {};

  void _applySheets() {
    for (final read in _sheetReadsInOrder()) {
      read();
    }
  }

  /// The sheets of the parsed document, one read each in cascade order: the
  /// `<style>` and `<link>` elements, the sheets added besides them, then
  /// each shadow root's elements and the sheets script adopted into it, as
  /// each shadow root styles its own tree.
  List<void Function()> _sheetReadsInOrder() {
    final result = parsed;
    if (result == null) return const [];
    styles.quirksMode = result.quirksMode;
    fontFaces.clear();
    return [
      ..._elementSheetReads(result.root, 0),
      for (final css in extraSheets)
        () => fontFaces.addAll(styles.addAuthorSheet(css).fontFaces),
      for (final MapEntry(value: root) in arena.shadow.roots.toList()) ...[
        ..._elementSheetReads(root, root),
        for (final css in extraScopedSheets[root] ?? const <String>[])
          () => fontFaces.addAll(
            styles.addAuthorSheet(css, scope: root).fontFaces,
          ),
      ],
    ];
  }

  /// A read of each `<style>` and `<link>` element under [top], for the tree
  /// [scope] stands for.
  List<void Function()> _elementSheetReads(int top, int scope) => [
    for (final node in arena.descendants(top))
      if (_mayHoldSheet(node)) () => _applySheetElement(node, scope),
  ];

  bool _mayHoldSheet(int node) {
    final tag = arena.tagAtom[node];
    return tag == Atoms.style || tag == Atoms.link;
  }

  /// Whether the sheet of [node] is off: script turned it off through
  /// `sheet.disabled`, or it is a `<link>` with a `disabled` attribute,
  /// which a `<style>` does not have.
  bool _sheetOff(int node) {
    if (scripts case final StyleSheetHost sheets
        when sheets.styleSheetDisabled(node)) {
      return true;
    }
    return arena.tagAtom[node] == Atoms.link &&
        arena.hasAttribute(node, arena.atoms.intern('disabled'));
  }

  /// Adds the sheet of [node] when it is a `<style>`, or a stylesheet
  /// `<link>` whose file is at hand.
  void _applySheetElement(int node, int scope) {
    final tag = arena.tagAtom[node];
    if (tag != Atoms.style && tag != Atoms.link) return;
    if (_sheetOff(node)) return;
    final media = arena.attribute(node, arena.atoms.intern('media')) ?? '';
    if (tag == Atoms.style) {
      if (refusedStyles.contains(node)) return;
      _addSheet(arena.textContent(node), [media], scope: scope);
      return;
    }
    final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
    if (!rel.split(RegExp(r'\s+')).contains('stylesheet')) return;
    final href = arena.attribute(node, Atoms.hrefAttr);
    if (href == null || _isPrintOnly(media)) return;
    final css = _readSheet(href);
    if (css == null) return;
    _addSheet(css, [media], source: href, scope: scope);
  }

  /// Adds the sheets of the `<style>` and `<link>` elements [nodes], which a
  /// parse still running added after the others, without reading every
  /// sheet again; the elements styled so far are styled again, those that
  /// wait stay waiting. Returns `false` when sheets that come after them
  /// in the cascade, adopted or of shadow trees, mean they must all be read
  /// again instead.
  bool addParsedSheets(Iterable<int> nodes) {
    if (extraSheets.isNotEmpty || !arena.shadow.isEmpty) return false;
    final clock = Stopwatch()..start();
    for (final node in nodes) {
      _applySheetElement(node, 0);
    }
    arena.markDirty(parsed?.root ?? 0, DirtyFlags.style);
    styleMicros += clock.elapsedMicroseconds;
    return true;
  }

  /// Parses the sheet the `<style>` or `<link>` [node] adds into the shared
  /// sheet cache without adding it, so adding it later only files what was
  /// parsed: a host can parse the sheets a running parse reached one at a
  /// time and add them together. A sheet that imports others is left to be
  /// read when it is added.
  void prepareSheet(int node) {
    final tag = arena.tagAtom[node];
    if (tag != Atoms.style && tag != Atoms.link) return;
    if (_sheetOff(node)) return;
    final media = arena.attribute(node, arena.atoms.intern('media')) ?? '';
    String? css;
    String? source;
    if (tag == Atoms.style) {
      if (refusedStyles.contains(node)) return;
      css = arena.textContent(node);
    } else {
      final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
      if (!rel.split(RegExp(r'\s+')).contains('stylesheet')) return;
      final href = arena.attribute(node, Atoms.hrefAttr);
      if (href == null || _isPrintOnly(media)) return;
      css = _readSheet(href);
      source = href;
    }
    if (css == null || _sheetTexts.importsOthers(css, source, [media])) return;
    final clock = Stopwatch()..start();
    styles.parseSheet(_prepared(css, source, [media]));
    styleMicros += clock.elapsedMicroseconds;
  }

  /// The `<style>` and `<link>` elements of the document in tree order,
  /// whose sheets a host may [prepareSheet] before it reads them again.
  List<int> get sheetNodes => _sheetElements(parsed?.root ?? 0);

  String? _readSheet(String href) {
    dependencies.add(href);
    return resolveStyleSheet?.call(href);
  }

  void _addSheet(
    String css,
    List<String> medias, {
    String? source,
    int depth = 0,
    int scope = 0,
  }) {
    if (depth < 4 && _sheetTexts.importsOthers(css, source, medias)) {
      final parsedSheet = styles.parseSheet(css);
      final imports = parsedSheet.imports;
      final conditions = parsedSheet.importMedia;
      for (var index = 0; index < imports.length; index++) {
        final url = imports[index];
        final imported = _readSheet(_relativeTo(source, url));
        if (imported != null) {
          _addSheet(
            imported,
            [...medias, conditions[index]],
            source: _relativeTo(source, url),
            depth: depth + 1,
            scope: scope,
          );
        }
      }
    }
    final prepared = _prepared(css, source, medias);
    final sheet = styles.addAuthorSheet(prepared, scope: scope);
    fontFaces.addAll(sheet.fontFaces);
  }

  /// The text the cascade parses for [css] read from [source] under
  /// [medias]: its `url()`s made relative to the page and its media
  /// conditions around it, made once while it is read as before.
  String _prepared(String css, String? source, List<String> medias) =>
      _sheetTexts.prepared(css, source, medias, () {
        var wrapped = _absolutizeUrls(css, source);
        for (final media in medias.reversed) {
          final text = media.trim();
          if (text.isEmpty || text == 'all') continue;
          wrapped = '@media $text { $wrapped }';
        }
        return wrapped;
      });

  /// The text the cascade will parse for the stylesheet `<link>` whose
  /// `href` [isFile] picks, once the file is at hand, so a host can parse
  /// it ahead elsewhere; `null` when no such link reads a file without
  /// `@import`.
  String? preparedLinkedSheet(bool Function(String href) isFile) {
    final root = parsed?.root ?? 0;
    for (final node in _sheetElements(root)) {
      if (arena.tagAtom[node] != Atoms.link) continue;
      final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
      if (!rel.split(RegExp(r'\s+')).contains('stylesheet')) continue;
      final href = arena.attribute(node, Atoms.hrefAttr);
      if (href == null || !isFile(href)) continue;
      final media = arena.attribute(node, arena.atoms.intern('media')) ?? '';
      if (_isPrintOnly(media)) return null;
      final css = _readSheet(href);
      if (css == null) return null;
      if (_sheetTexts.importsOthers(css, href, [media])) return null;
      return _prepared(css, href, [media]);
    }
    return null;
  }

  /// The texts sheets were made into, read again on every sheet change. A
  /// host that loads a page again, as each edit of a previewed file does,
  /// gives each of its documents the same, so a sheet read as before is
  /// neither scanned nor rewritten again, nor the copy looked up again.
  final SheetTexts _sheetTexts;

  /// How many sheet reads found the text made before, for tests.
  int get sheetTextHits => _sheetTexts.hits;

  /// The stylesheet texts the document holds, for tests.
  Iterable<String> get heldSheetTexts => _sheetTexts.held;

  static final RegExp _cssUrl = RegExp(
    r'''url\(\s*(["']?)([^"')]+)\1\s*\)''',
  );

  /// Rewrites `url()` references in a linked sheet so they are relative to
  /// the page rather than to the sheet's own folder. A sheet none of whose
  /// references change comes back as it is: a framework's sheet of data
  /// URIs and absolute addresses is not copied, which for a sheet of a few
  /// hundred kilobytes was most of the time it took to add.
  String _absolutizeUrls(String css, String? source) {
    if (source == null || !css.contains('url(')) return css;
    final origin = _origin.firstMatch(source)?.group(0);
    StringBuffer? out;
    var copied = 0;
    for (final match in _cssUrl.allMatches(css)) {
      final url = (match.group(2) ?? '').trim();
      final replacement = _rewrittenUrl(url, source, origin);
      if (replacement == null) continue;
      final buffer = out ??= StringBuffer();
      buffer
        ..write(css.substring(copied, match.start))
        ..write(replacement);
      copied = match.end;
    }
    if (out == null) return css;
    out.write(css.substring(copied));
    return out.toString();
  }

  static final RegExp _origin = RegExp(
    r'^https?://[^/]+',
    caseSensitive: false,
  );

  /// What a `url()` of [url] in a sheet read from [source] becomes, or
  /// `null` when it stays as it is.
  String? _rewrittenUrl(String url, String source, String? origin) {
    // A root-relative address in a remote sheet means that site's root.
    if (origin != null && url.startsWith('/') && !url.startsWith('//')) {
      return 'url("$origin$url")';
    }
    final keep =
        url.startsWith('data:') ||
        url.startsWith('#') ||
        url.startsWith('/') ||
        url.contains(':');
    if (keep) return null;
    final relative = _relativeTo(source, url);
    if (relative == url) return null;
    return 'url("$relative")';
  }

  String _relativeTo(String? source, String url) {
    if (source == null) return url;
    final isWebSource =
        source.startsWith('http://') || source.startsWith('https://');
    final isAbsolute = url.startsWith('/') || url.contains(':');
    if (isWebSource && !url.startsWith('data:') && !url.startsWith('#')) {
      final base = Uri.tryParse(source);
      final target = Uri.tryParse(url);
      if (base != null && target != null) {
        return base.resolveUri(target).toString();
      }
    }
    if (isAbsolute) return url;
    final slash = source.lastIndexOf('/');
    if (slash < 0) return url;
    return '${source.substring(0, slash + 1)}$url';
  }

  /// How many times [reloadStyles] read the sheets, and how many of those
  /// restyled any element, for tests and profiling.
  int sheetReads = 0;
  int sheetRestyles = 0;

  /// Re-reads the style elements, linked sheets and extra sheets, and
  /// restyles everything, unless they turn out to be the sheets there were,
  /// or those and sheets put among them, which restyle only the elements
  /// their rules can reach ([StyleEngine.keepIndex]). Layout is kept where no style
  /// changed: restyling flags each box whose style moves its layout, as any
  /// restyle does, so a sheet a script adds after reading geometry does not
  /// throw away what that read laid out. With [later] they are only flagged
  /// even before the first paint, for a host that styles them in slices.
  void reloadStyles({bool later = false}) {
    final clock = Stopwatch()..start();
    sheetReads++;
    styles.clearAuthorSheets();
    _applySheets();
    final pass = styles.stats.nodesStyled;
    final kept = styles.keepIndex();
    if (!kept) _laidOut = false;
    // The view restyles a page it shows in slices, over its frames.
    if (restyleSlice != null && (paintCount > 0 || later)) {
      if (!kept) styles.flagAll();
      if (arena.pipelineDirtyMask & DirtyFlags.style != 0) sheetRestyles++;
      styleMicros += clock.elapsedMicroseconds;
      return;
    }
    switch (kept) {
      case false:
        styles.resolveAll();
        if (animations.afterStyle()) styles.resolveDirty();
      case true:
        // Only the elements the new rules can reach are flagged.
        styles.resolveDirty();
        if (animations.afterStyle()) styles.resolveDirty();
    }
    if (styles.stats.nodesStyled != pass) sheetRestyles++;
    styleMicros += clock.elapsedMicroseconds;
  }

  /// How long a frame of the view may restyle the page it shows before it
  /// paints the page as laid out before and goes on in the next frame;
  /// `null` restyles at once. Only the view's frames slice: a script that
  /// reads styles or geometry finishes the restyle first.
  Duration? restyleSlice;

  /// Whether the view's frames restyle in slices whether or not it moves,
  /// and before the first paint once laid out: a host that brings a page
  /// in piece by piece while it is shown and styles each piece in slices
  /// sets it until the page is all in, so a frame does not style at once
  /// what the host is styling a slice at a time.
  bool restyleInSlices = false;

  /// Whether a restyle sliced over the view's frames has elements left, or
  /// elements wait to be styled a slice at a time before the view is first
  /// laid out ([restyleSlice]).
  bool get restyleLeft => _restyleLeft;
  var _restyleLeft = false;

  /// Whether a frame laid the view out since the page was loaded: until
  /// then a host with a [restyleSlice] first styles, a slice at a time,
  /// what the first pass left waiting.
  var _viewLaidOut = false;

  /// Whether a `media` attribute names only media a screen is not: a sheet
  /// that never applies is not worth fetching.
  static bool _isPrintOnly(String? media) {
    final text = (media ?? '').trim().toLowerCase();
    return text == 'print' || text == 'speech';
  }

  /// The `@import` addresses of each sheet text read by [missingSheets],
  /// which runs again for every file that arrives before the first paint.
  final Map<int, (String, List<String>)> _importScans = {};

  List<String> _importsOf(String css) {
    final key = css.hashCode;
    if (_importScans[key] case (
      final scanned,
      final urls,
    ) when identical(scanned, css) || scanned == css) {
      return urls;
    }
    final urls = <String>[
      if (SheetTexts.hasImport(css))
        for (final match in _importRule.allMatches(css))
          if ((match.group(1) ?? match.group(2) ?? match.group(3) ?? '').trim()
              case final url when url.isNotEmpty)
            url,
    ];
    _importScans[key] = (css, urls);
    return urls;
  }

  static final RegExp _importRule = RegExp(
    r'''@import\s+(?:url\(\s*)?(?:"([^"]*)"|'([^']*)'|([^\s)"';]+))''',
    caseSensitive: false,
  );

  /// The `<style>` and `<link>` elements under the root in document order,
  /// and the tree version they were found at: [missingSheets] runs for
  /// every file that arrives before the first paint, and the tree seldom
  /// changes in between.
  List<int> _sheetNodes = const [];
  var _sheetNodesVersion = -1;
  var _sheetNodesLength = -1;

  List<int> _sheetElements(int root) {
    final isCurrent =
        _sheetNodesVersion == arena.structureVersion &&
        _sheetNodesLength == arena.length;
    if (isCurrent) return _sheetNodes;
    _sheetNodes = [
      for (final node in arena.descendants(root))
        if (arena.tagAtom[node] case Atoms.style || Atoms.link) node,
    ];
    _sheetNodesVersion = arena.structureVersion;
    _sheetNodesLength = arena.length;
    return _sheetNodes;
  }

  /// The stylesheets the document links or imports that [resolveStyleSheet]
  /// cannot supply yet. Asking the resolver is what lets a host start
  /// fetching them. A link meant only for print is neither read nor listed;
  /// `blocking` is false for the imports of a print-only `<style>`, which a
  /// browser does not wait for before painting.
  List<({String href, bool blocking})> missingSheets() {
    final result = parsed;
    if (result == null) return const [];
    final missing = <({String href, bool blocking})>[];
    final seen = <String>{};
    late void Function(String href, bool blocking, int depth) visitHref;
    void visitText(String css, String? source, bool blocking, int depth) {
      if (depth >= 4) return;
      for (final url in _importsOf(css)) {
        visitHref(_relativeTo(source, url), blocking, depth + 1);
      }
    }

    visitHref = (href, blocking, depth) {
      if (!seen.add(href)) return;
      final css = _readSheet(href);
      if (css == null) {
        missing.add((href: href, blocking: blocking));
        return;
      }
      visitText(css, href, blocking, depth);
    };

    for (final node in _sheetElements(result.root)) {
      final tag = arena.tagAtom[node];
      if (_sheetOff(node)) continue;
      final media = arena.attribute(node, arena.atoms.intern('media'));
      if (tag == Atoms.style) {
        visitText(arena.textContent(node), null, !_isPrintOnly(media), 0);
        continue;
      }
      if (_isPrintOnly(media)) continue;
      final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
      if (!rel.split(RegExp(r'\s+')).contains('stylesheet')) continue;
      final href = arena.attribute(node, Atoms.hrefAttr);
      if (href == null) continue;
      visitHref(href, true, 0);
    }
    return missing;
  }

  /// Changes what media queries see, restyling if it matters.
  void setEnvironment(MediaEnvironment environment) {
    _environment = environment;
    switch (styles.applyEnvironment(environment)) {
      case EnvironmentChange.none:
        return;
      case EnvironmentChange.flagged:
        styles.resolveDirty();
      case EnvironmentChange.all:
        styles.resolveAll();
    }
    layout.store.invalidateAll();
    _laidOut = false;
  }

  /// Brings styles and layout up to date for a viewport and returns the
  /// document height. Does nothing when nothing changed.
  ///
  /// With [visibleBottom], the document y of the bottom of what is shown,
  /// only the page down to a margin past it is laid out: blocks further down
  /// get estimated heights, and the document height is an estimate until a
  /// pump without it, or [layoutFor], lays them out.
  ///
  /// With [sliced], as for a frame of the view, a restyle of a page already
  /// shown takes at most [restyleSlice]; when elements are left the page
  /// keeps the layout it had, and [restyleLeft] says so.
  ///
  /// With [styleReach] the restyle goes in document order only as far as
  /// the end of that element's subtree, as [layoutFor] needs, and the rest
  /// waits for the next pump.
  double pump(
    double width,
    double height, {
    double? visibleBottom,
    bool sliced = false,
    int styleReach = DocumentArena.noNode,
  }) {
    final result = _pump(
      width,
      height,
      visibleBottom: visibleBottom,
      sliced: sliced,
      styleReach: styleReach,
    );
    final bottom = visibleBottom ?? height;
    _admitNearPictures(bottom - height, bottom);
    return result;
  }

  /// How far past the view Chrome starts loading a `loading="lazy"`
  /// picture.
  static const double lazyPictureMargin = 1250;

  /// Lets the pictures that wait for the view to near them load once they
  /// stand within [lazyPictureMargin] of the view from [top] to [bottom],
  /// as Chrome loads lazy pictures; the others keep the box their
  /// attributes give.
  void _admitNearPictures(double top, double bottom) {
    final replaced = layout.replaced;
    final waiting = replaced.waitingForView;
    if (waiting.isEmpty) return;
    for (final node in waiting.toList()) {
      if (!arena.isConnected(node) || layout.deferral.isDeferred(node)) {
        continue;
      }
      final box = layout.borderBoxInDocument(node);
      final near =
          box.bottom >= top - lazyPictureMargin &&
          box.top <= bottom + lazyPictureMargin;
      if (near) replaced.nearView(node);
    }
  }

  double _pump(
    double width,
    double height, {
    double? visibleBottom,
    bool sliced = false,
    int styleReach = DocumentArena.noNode,
  }) {
    // The tree is in the middle of a script task, or a page being loaded
    // is about to replace it: the view keeps what it laid out before.
    final sameView =
        width == layout.viewportWidth && height == layout.viewportHeight;
    final holds = _taskStopped || isLeaving;
    if (_laidOut && sameView && holds) return layout.documentHeight;
    if (width != _environment.width || height != _environment.height) {
      setEnvironment(_environment.resized(width, height));
    }
    _flushHeldBoxes();
    final clock = Stopwatch()..start();
    final slice = restyleSlice;
    final shown = paintCount > 0 || (restyleInSlices && _laidOut);
    if (sliced && slice != null && sameView && shown) {
      if (!styles.restyleSlice(slice)) {
        _restyleLeft = true;
        styleMicros += clock.elapsedMicroseconds;
        return layout.documentHeight;
      }
    }
    _restyleLeft = false;
    // A restyle raises the layout flag itself where a value layout reads
    // changed, so a change only painting shows needs no layout pass.
    _restyle(styleReach);
    // Transitions and animations the pass above started take hold before
    // anything is laid out or painted.
    if (animations.afterStyle()) _restyle(styleReach);
    animations.styledAFrame = true;
    styleMicros += clock.elapsedMicroseconds;
    final layoutClock = Stopwatch()..start();
    final wanted = visibleBottom ?? double.infinity;
    final needsLayout =
        !_laidOut ||
        layout.deviceScale != _laidOutScale ||
        arena.pipelineDirtyMask & DirtyFlags.layout != 0 ||
        width != layout.viewportWidth ||
        height != layout.viewportHeight ||
        _reaches(wanted, height);
    if (!needsLayout) return layout.documentHeight;
    // A host that styles in slices styles what the first pass left waiting
    // a slice at a time before the frame that first lays out the view, which
    // would style it one element at a time as it reached it: github.com's
    // first frame styled 1,550 elements so, 65 to 130 ms of a 110 to 175 ms
    // stretch. The host keeps what it showed until then.
    if (slice != null &&
        slice > Duration.zero &&
        visibleBottom != null &&
        !_viewLaidOut &&
        styles.hasWaiting) {
      final waitClock = Stopwatch()..start();
      final left = slice - clock.elapsed;
      final done = styles.styleWaitingSlice(switch (left.isNegative) {
        true => Duration.zero,
        false => left,
      });
      styleMicros += waitClock.elapsedMicroseconds;
      if (!done) {
        _restyleLeft = true;
        return layout.documentHeight;
      }
    }
    // The first frame of a page lays out its view and a little past it;
    // the rest of the margin comes in idle time, so that frame is short.
    // So does a frame of a page the user moves: after a script put in a
    // large fragment, the margin of github.com's view took 60 ms of a
    // frame.
    final ahead = switch (_laidOut && !sliced) {
      true => aheadScreens,
      false => firstAheadScreens,
    };
    final until = switch (visibleBottom) {
      null => double.infinity,
      final bottom => bottom + height * ahead,
    };
    if (visibleBottom != null) _visibleBottom = visibleBottom;
    final mark = _layoutMark;
    var result = _layoutPass(width, height, until);
    _laidOut = true;
    if (visibleBottom != null) _viewLaidOut = true;
    _laidOutScale = layout.deviceScale;
    // Boxes scroll and view timelines measure may have moved.
    if (animations.hasScrollDriven && animations.afterLayout()) {
      _restyle(styleReach);
      if (arena.pipelineDirtyMask & DirtyFlags.layout != 0) {
        result = _layoutPass(width, height, until);
      }
    }
    final trigger =
        _pumpTrigger ??
        switch (visibleBottom) {
          null => LayoutTrigger.whole,
          _ => LayoutTrigger.frame,
        };
    _countLayout(trigger, layoutClock, mark);
    return result;
  }

  double _layoutPass(double width, double height, double until) {
    var result = _layOut(width, height, until: until);
    // Container queries read sizes layout just settled. A changed answer
    // restyles that container's subtree, which is laid out once more.
    for (var pass = 0; pass < 3 && styles.updateContainerQueries(); pass++) {
      styles.resolveDirty();
      result = _layOut(width, height, until: until);
    }
    arena.pipelineDirtyMask &= ~DirtyFlags.layout;
    final full = (_visibleBottom ?? 0) + height * aheadScreens;
    _shortOfMargin = until.isFinite && until < full;
    return result;
  }

  /// Whether the last pass stopped short of the margin a viewport pump lays
  /// out past the view, as the first frame of a page does; idle layout
  /// brings the rest, and frames wait for it unless the view itself runs
  /// past what was laid out.
  var _shortOfMargin = false;

  /// One layout pass, then again while elements it styled on its way got
  /// generated boxes, which change what it lays out.
  double _layOut(
    double width,
    double height, {
    double until = double.infinity,
    int target = DocumentArena.noNode,
  }) {
    var result = layout.layoutDocument(
      width,
      height,
      until: until,
      target: target,
    );
    for (var round = 0; round < 3 && _flushHeldBoxes(); round++) {
      result = layout.layoutDocument(
        width,
        height,
        until: until,
        target: target,
      );
    }
    return result;
  }

  /// Gives elements styled during the pass their generated boxes and
  /// counters; what holds a changed box is measured again.
  bool _flushHeldBoxes() {
    final changed = styles.flushHeldBoxes();
    if (changed.isEmpty) return false;
    changed.forEach(layout.forgetUp);
    layout.deferral.forgetScans();
    return true;
  }

  /// Whether the page below what was laid out still holds estimates. Those
  /// past the view of a box that scrolls on its own are not counted: only
  /// scrolling that box lays them out.
  bool get hasEstimates {
    final deferral = layout.deferral;
    if (!_laidOut || deferral.isComplete) return false;
    return deferral.laidOutTo < layout.documentHeight;
  }

  /// Lays out [distance] more of the page past what the last pass reached,
  /// for idle time, so a scroll finds it laid out. Returns the document
  /// height, or `null` when there was nothing to do now: everything is laid
  /// out, or a change waits for the next [pump], which lays it out itself.
  double? layoutAhead(double distance) {
    if (!hasEstimates || _taskStopped || isLeaving) return null;
    final waiting =
        arena.pipelineDirtyMask & (DirtyFlags.style | DirtyFlags.layout) != 0;
    if (waiting) return null;
    final clock = Stopwatch()..start();
    final mark = _layoutMark;
    final result = _layoutPass(
      layout.viewportWidth,
      layout.viewportHeight,
      layout.deferral.laidOutTo + distance,
    );
    _countLayout(LayoutTrigger.ahead, clock, mark);
    return result;
  }

  /// Whether a page being loaded is about to replace this one: its frames
  /// show what was laid out before and it lays out nothing ahead of the
  /// view, so the frames until the next page shows are not spent on it. A
  /// page kept for back and forward is shown again with it unset.
  bool isLeaving = false;

  /// The bottom of what the view showed at its last pump.
  double? _visibleBottom;

  /// How many screens past the view a viewport pump lays out.
  static const double aheadScreens = ViewportDeferral.aheadScreens;

  /// How many screens past the view the first pump of a page lays out.
  static const double firstAheadScreens = 0.25;

  /// Whether showing down to [bottom] needs more of the page laid out: the
  /// last pass stopped less than half a screen past it, or, while idle
  /// layout fills the margin of a first frame, before it.
  bool _reaches(double bottom, double height) {
    final deferral = layout.deferral;
    if (deferral.isComplete) return false;
    final margin = switch (_shortOfMargin) {
      true => 0.0,
      false => height / 2,
    };
    return bottom > deferral.laidOutTo - margin;
  }

  /// Whether showing the page down to the document y [bottom] needs a layout
  /// pass first, so a scroll can ask for one instead of only a repaint.
  bool needsLayoutFor(double bottom) => _reaches(bottom, layout.viewportHeight);

  void _restyle(int reach) {
    _remeasureCh();
    if (reach == DocumentArena.noNode) {
      styles.resolveDirty();
      return;
    }
    styles.restyleThrough(reach);
  }

  /// Restyles [node] and its ancestors, or the whole page for
  /// [DocumentArena.noNode]: a computed-style read needs no more.
  void _restyleChain(int node) {
    if (node == DocumentArena.noNode) {
      styles.resolveDirty();
      return;
    }
    styles.restyleThrough(node, chainOnly: true);
  }

  /// Whether [node], once it and its ancestors are restyled, is in no box
  /// because it or an ancestor is not shown: its geometry reads as none
  /// without a layout. github.com read the size of a box in a closed
  /// dialog after each sheet that came, restyling and laying out the page
  /// before it, 30 to 40 ms a read.
  bool _notShown(int node) {
    _restyleChain(node);
    var cursor = node;
    while (cursor > 0 && arena.isElement(cursor)) {
      if (styles.styleOf(cursor).isDisplayNone) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  /// Brings the style of [node] up to date for a script's read, and no
  /// more: the restyle waiting goes as far as [node]'s subtree in
  /// document order, which holds everything its style depends on, and
  /// nothing is laid out.
  void styleFor(int node) {
    _flushHeldBoxes();
    final clock = Stopwatch()..start();
    _restyleChain(_styleTarget(node));
    if (animations.afterStyle()) _restyleChain(_styleTarget(node));
    animations.styledAFrame = true;
    styleMicros += clock.elapsedMicroseconds;
  }

  /// The min-content and max-content widths of the page, its root's margins
  /// included, with its styles brought up to date first and nothing laid
  /// out: what a view sized to fit its page reads (see
  /// [LayoutEngine.documentWidths]).
  (double, double) contentWidths() {
    _flushHeldBoxes();
    final clock = Stopwatch()..start();
    _restyle(DocumentArena.noNode);
    if (animations.afterStyle()) _restyle(DocumentArena.noNode);
    styleMicros += clock.elapsedMicroseconds;
    var widths = layout.documentWidths();
    // Elements styled on the way get their generated boxes after it, which
    // change what it measures.
    for (var round = 0; round < 3 && _flushHeldBoxes(); round++) {
      widths = layout.documentWidths();
    }
    return widths;
  }

  /// The element a read's restyle stops after, or [DocumentArena.noNode]
  /// for the whole restyle: before the first paint, which restyles the
  /// whole page in one go anyway, a read that left the rest to it made
  /// that frame the longest stretch of the load.
  int _styleTarget(int node) {
    final scoped = paintCount > 0 && node > 0 && node < arena.length;
    return switch (scoped) {
      true => node,
      false => DocumentArena.noNode,
    };
  }

  /// How far in document order the restyle before a geometry read of
  /// [node] must go, see [StyleReach.of]; [DocumentArena.noNode], the
  /// whole restyle, for a page not painted yet.
  int _styleReach(int node) {
    final target = _styleTarget(node);
    if (!_laidOut || target == DocumentArena.noNode) {
      return DocumentArena.noNode;
    }
    // The styles on the way up decide how far the restyle reaches.
    styles.restyleThrough(target);
    return StyleReach.of(arena, styles, target);
  }

  /// Lays out what places and sizes [node] exactly, as script geometry reads
  /// need, and as little else as that allows.
  void layoutFor(int node) {
    final width = layout.viewportWidth;
    final height = layout.viewportHeight;
    if (_readLaysOutItsBox(width, height)) {
      _layoutTarget(node, width, height);
      return;
    }
    _pumpTrigger = LayoutTrigger.read;
    try {
      pump(
        width,
        height,
        visibleBottom: _visibleBottom ?? height,
        styleReach: _styleReach(node),
      );
    } finally {
      _pumpTrigger = null;
    }
    if (layout.deferral.isExact(node)) return;
    final clock = Stopwatch()..start();
    final mark = _layoutMark;
    _layOut(width, height, until: layout.deferral.limit, target: node);
    // What the pass held for did not settle the box, so lay out the rest.
    if (!layout.deferral.isExact(node)) {
      fullReads++;
      _layOut(width, height);
    }
    _countLayout(LayoutTrigger.read, clock, mark);
  }

  /// Whether a geometry read may lay out only what places and sizes its
  /// box: the page is shown, and the view's frames lay out what is in
  /// sight and past it. On github.com a read after the page put in a large
  /// fragment laid out the view and its margin, 57 to 135 ms, where its
  /// own box took 3 to 12.
  bool _viewLaysOutTheRest(double width, double height) =>
      _laidOut &&
      paintCount > 0 &&
      restyleSlice != null &&
      !isLeaving &&
      width == _environment.width &&
      height == _environment.height;

  /// Whether a geometry read lays out only what places and sizes its box:
  /// on a shown page, as [_viewLaysOutTheRest] says, or before the page's
  /// first frame, which lays out the view in any case. A read that laid
  /// out the view first did that frame's work, and again after each change
  /// the page's scripts made before it: fontawesome.com read three boxes
  /// as its scripts filled its icon grid, laying out the view three times,
  /// 140 ms, where the boxes took 30.
  bool _readLaysOutItsBox(double width, double height) =>
      _viewLaysOutTheRest(width, height) || _firstFrameDue(width, height);

  /// Whether the page is not painted yet and its first frame, at the size
  /// the view gave, is still to come.
  bool _firstFrameDue(double width, double height) =>
      paintCount == 0 &&
      !isLeaving &&
      width > 0 &&
      height > 0 &&
      width == _environment.width &&
      height == _environment.height;

  void _layoutTarget(int node, double width, double height) {
    _flushHeldBoxes();
    if (_notShown(node)) return;
    final styleClock = Stopwatch()..start();
    final reach = _styleReach(node);
    _restyle(reach);
    if (animations.afterStyle()) _restyle(reach);
    animations.styledAFrame = true;
    styleMicros += styleClock.elapsedMicroseconds;
    final waiting = arena.pipelineDirtyMask & DirtyFlags.layout != 0;
    if (!waiting && layout.deferral.isExact(node)) return;
    final clock = Stopwatch()..start();
    final mark = _layoutMark;
    // Below the box, what changed is estimated until a frame reaches it.
    _layOut(width, height, until: 0, target: node);
    for (var pass = 0; pass < 3 && styles.updateContainerQueries(); pass++) {
      styles.resolveDirty();
      _layOut(width, height, until: 0, target: node);
    }
    if (!layout.deferral.isExact(node)) {
      fullReads++;
      _layOut(width, height);
    }
    // What the pass did not reach waits under its estimates, which the
    // view's next frame lays out; the next read finds its box exact or
    // lays out as far as it, instead of passing over the page again, 3 ms
    // a read on github.com.
    arena.pipelineDirtyMask &= ~DirtyFlags.layout;
    _countLayout(LayoutTrigger.read, clock, mark);
  }

  /// Lays out what a read of [node]'s width needs, as `clientWidth` and
  /// `offsetWidth` do, and answers whether [node]'s width is now exact;
  /// `false` leaves the read to [layoutFor]. Only [node] and the boxes
  /// holding it are laid out: how tall a box is never makes another box
  /// wider, so what is before it in the page, which places it down the
  /// page, waits under estimates like what is after it. github.com read
  /// the width of a box below its contribution calendar right after
  /// putting the calendar in, and a layout of what places that box laid
  /// out the calendar's 2,500 boxes, 60 to 80 ms.
  bool layoutWidthFor(int node) {
    final width = layout.viewportWidth;
    final height = layout.viewportHeight;
    if (!_readLaysOutItsBox(width, height)) return false;
    _flushHeldBoxes();
    if (_notShown(node)) return false;
    final styleClock = Stopwatch()..start();
    final reach = _styleReach(node);
    _restyle(reach);
    if (animations.afterStyle()) _restyle(reach);
    animations.styledAFrame = true;
    styleMicros += styleClock.elapsedMicroseconds;
    // The width of a box in a line is its fragments', which only a layout
    // of what places it gives.
    if (!_widthFollowsFromAbove(node)) return false;
    if (_floatsLeaveWidthOpen(node)) return false;
    final waiting = arena.pipelineDirtyMask & DirtyFlags.layout != 0;
    final deferral = layout.deferral;
    final settled = deferral.isExact(node) || deferral.widthSettled(node);
    if (!waiting && settled) return true;
    final clock = Stopwatch()..start();
    final mark = _layoutMark;
    deferral.widthOnly = true;
    try {
      _layOut(width, height, until: 0, target: node);
    } finally {
      deferral.widthOnly = false;
    }
    final queried = styles.updateContainerQueries();
    if (queried) styles.resolveDirty();
    _countLayout(LayoutTrigger.read, clock, mark);
    if (queried || !deferral.widthSettled(node)) return false;
    // What the pass estimated waits for the view's next frame, and a read
    // of where a box is lays out as far as that box, as after [layoutFor].
    arena.pipelineDirtyMask &= ~DirtyFlags.layout;
    widthReads++;
    return true;
  }

  /// Whether a width or offset pass for [node] would end unsure of its
  /// width: before the first frame what is before the box is not laid out,
  /// so a float there may reach it, and the read lays out what places the
  /// box anyway. troyhunt.com read the offsetWidth of a box after its
  /// floated columns, and the pass laid out the columns for nothing, then
  /// again with what places the box, 15 ms.
  bool _floatsLeaveWidthOpen(int node) =>
      paintCount == 0 && layout.deferral.floatsMayReach(node);

  /// Whether the width of [node] follows from the boxes holding it alone:
  /// each is a block-level box laid out in the page's own writing mode,
  /// none takes its size from a ratio, and none sits in a line, whose
  /// breaks follow from what is before it.
  bool _widthFollowsFromAbove(int node) {
    if (layout.writing.inUse) return false;
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final style = layout.style(cursor);
      final blockLevel = switch (style.display) {
        Kw.block ||
        Kw.listItem ||
        Kw.flex ||
        Kw.grid ||
        Kw.flowRoot ||
        Kw.table ||
        Kw.tableRow ||
        Kw.tableCell => true,
        _ => false,
      };
      if (!blockLevel || layout.block.aspectRatio(style) != null) return false;
      cursor = arena.flatParent(cursor);
    }
    return cursor == DocumentArena.noNode || !arena.isElement(cursor);
  }

  /// Width reads [layoutWidthFor] answered; for tests and profiling.
  int widthReads = 0;

  /// Lays out what a read of where [node] sits in its offset parent needs,
  /// as `offsetTop` and `offsetLeft` do, and answers whether that place is
  /// now exact; `false` leaves the read to [layoutFor]. The offset parent
  /// and the boxes holding it are laid out for their widths, and of what
  /// the offset parent holds, what comes before [node]; the rest of the
  /// page, which only moves the offset parent and [node] together, waits
  /// under estimates. Before the first frame, which lays out the view in
  /// any case, the read does not do that frame's work. developer.mozilla.org
  /// reads the `offsetTop` of the current page's link in its sidebar, a
  /// box that scrolls in a grid beside the article, before its first
  /// frame, and the read laid out the article with the view, 40 ms.
  bool layoutOffsetFor(int node) {
    final width = layout.viewportWidth;
    final height = layout.viewportHeight;
    final painted = _viewLaysOutTheRest(width, height);
    final firstFrameDue =
        paintCount == 0 && !isLeaving && width > 0 && height > 0;
    if (!painted && !firstFrameDue) return false;
    _flushHeldBoxes();
    if (_notShown(node)) return false;
    final styleClock = Stopwatch()..start();
    final reach = _styleReach(node);
    _restyle(reach);
    if (animations.afterStyle()) _restyle(reach);
    animations.styledAFrame = true;
    styleMicros += styleClock.elapsedMicroseconds;
    final parent = ClientRects(layout).offsetParent(node);
    if (!_placeFollowsFrom(node, parent)) return false;
    if (_floatsLeaveWidthOpen(node)) return false;
    final deferral = layout.deferral;
    final waiting = arena.pipelineDirtyMask & DirtyFlags.layout != 0;
    final exact = deferral.isExact(node) && deferral.isExact(parent);
    if (!waiting && (exact || deferral.offsetSettled(node, parent))) {
      return true;
    }
    final clock = Stopwatch()..start();
    final mark = _layoutMark;
    deferral
      ..widthOnly = true
      ..offsetWithin = parent;
    try {
      _layOut(width, height, until: 0, target: node);
    } finally {
      deferral
        ..widthOnly = false
        ..offsetWithin = DocumentArena.noNode;
    }
    final queried = styles.updateContainerQueries();
    if (queried) styles.resolveDirty();
    _countLayout(LayoutTrigger.read, clock, mark);
    if (queried || !deferral.offsetSettled(node, parent)) return false;
    // The next frame lays out what the pass estimated, as after a width
    // read: the pass laid out nothing past the top of the page.
    arena.pipelineDirtyMask &= ~DirtyFlags.layout;
    offsetReads++;
    return true;
  }

  /// Whether where [node] sits in [parent], its offset parent, follows
  /// from [parent]'s width and what [parent] holds before [node]: [parent]
  /// lays out its content on its own, as a box that clips or scrolls it or
  /// one taken out of the flow does, so no float from outside reaches in,
  /// its width follows from the boxes holding it, and each box from [node]
  /// up to it sits in the flow of a block or a line, where nothing after a
  /// box moves it, rather than in a flex, grid or table box.
  bool _placeFollowsFrom(int node, int parent) {
    if (parent <= 0 || !arena.isElement(parent)) return false;
    if (!arena.isInside(node, parent)) return false;
    if (!_widthFollowsFromAbove(parent)) return false;
    final holder = layout.style(parent);
    final ownsItsFlow =
        holder.isScrollContainer ||
        holder.position == Kw.absolute ||
        holder.position == Kw.fixed;
    if (!ownsItsFlow) return false;
    var cursor = node;
    while (cursor != parent) {
      if (cursor == DocumentArena.noNode || !arena.isElement(cursor)) {
        return false;
      }
      final position = layout.style(cursor).position;
      if (position == Kw.absolute || position == Kw.fixed) return false;
      final container = arena.flatParent(cursor);
      if (container == DocumentArena.noNode) return false;
      final inFlow = switch (layout.style(container).display) {
        Kw.block ||
        Kw.listItem ||
        Kw.flowRoot ||
        Kw.inline ||
        Kw.inlineBlock => true,
        _ => false,
      };
      if (!inFlow) return false;
      cursor = container;
    }
    return true;
  }

  /// Reads of where a box sits [layoutOffsetFor] answered; for tests and
  /// profiling.
  int offsetReads = 0;

  /// The estimated box holding [node] when, without laying out more, it is
  /// certain that [node] starts below the document y [y], as an
  /// IntersectionObserver needs to know of a target far down the page;
  /// `null` when only a layout can tell.
  ui.Rect? estimatedBoxBelow(int node, double y) {
    final holder = layout.deferral.estimatedBelow(node, y);
    if (holder == DocumentArena.noNode) return null;
    return layout.borderBoxInDocument(holder);
  }

  /// Geometry reads that a targeted pass did not settle, so the whole page
  /// was laid out; for tests and profiling.
  int fullReads = 0;

  /// The first element with id [id], or [DocumentArena.noNode].
  int byId(String id) => arena.elementById(arena.atoms.intern(id));

  /// The first element named [tag] in document order.
  int byTag(String tag) {
    final atom = arena.atoms.intern(tag);
    final root = parsed?.root ?? 0;
    for (final node in arena.descendants(root)) {
      if (arena.tagAtom[node] == atom) return node;
    }
    return DocumentArena.noNode;
  }

  /// Lets go of what the page can build again for a page nobody looks at,
  /// such as one kept for back and forward or a tab in the background:
  /// shaped paragraphs and recorded text, and with [layout] the layout
  /// lanes, inline runs, paint lists and the metrics of shaped text too.
  /// The arena, styles and scripts stay; the next pump builds what it
  /// shows.
  void releaseCaches({bool layout = false}) {
    this.layout.paragraphs.clear();
    this.layout.pictures.clear();
    this.layout.shadowPictures.clear();
    if (!layout) return;
    this.layout.store.release();
    this.layout.scripts.clear();
    _laidOut = false;
  }

  /// Scrolls the page across, for a wheel or trackpad step of [dx] and [dy]
  /// or an arrow key: a step across as it is and, for a page written down
  /// from its root, a step down, when the page cannot scroll down, toward
  /// where its lines stack. Answers whether the page moved.
  bool scrollAcross(double dx, double dy) {
    final engine = layout;
    final delta = switch (engine.pageTurned) {
      true => _turnedStep(dx, dy),
      false => dx,
    };
    if (delta == 0 || !engine.scrollAcross(delta)) return false;
    notifyChanged();
    return true;
  }

  double _turnedStep(double dx, double dy) {
    final engine = layout;
    final scrollsDown = engine.documentHeight > engine.viewportHeight + 0.5;
    if (dx == 0 && scrollsDown) return 0;
    if (dx != 0) return dx;
    final towardStart = engine.writing.stacksFromRight(engine.rootElement());
    return switch (towardStart) {
      true => -dy,
      false => dy,
    };
  }

  /// Scrolls the page across to [x] as `scrollX` counts, as script asks.
  void scrollAcrossTo(double x) {
    if (!layout.scrollAcrossTo(x)) return;
    notifyChanged();
  }

  /// Tells listeners, such as the render object, that the document changed.
  void notifyChanged() {
    if (_disposed || _holdsForTask()) return;
    changeCount++;
    notifyListeners();
  }

  /// Whether a script task was stopped by its time slice and has not
  /// finished, so the tree may be half-way through its changes: the view
  /// scrolls over what it drew before and lays out nothing new.
  bool get isTaskStopped => _taskStopped;

  bool get _taskStopped => switch (scripts) {
    final TaskHost tasks => tasks.isBusy,
    _ => false,
  };

  var _changeHeld = false;

  /// Holds a change while a script task is stopped: the page keeps showing
  /// and scrolling what it drew before the task, as a browser does, and
  /// lays out and draws the change once the task is done.
  bool _holdsForTask() {
    if (scripts case final TaskHost tasks when tasks.isBusy) {
      if (_changeHeld) return true;
      _changeHeld = true;
      tasks.whenIdle(() {
        _changeHeld = false;
        notifyChanged();
      });
      return true;
    }
    return false;
  }

  /// Whether something on the page changes without the tree changing, as a
  /// `<canvas>` its scripts draw on does, so every tick has to repaint.
  bool liveContent = false;

  /// A clock tick: tells listeners only when the tick could have changed what
  /// the page shows. Edits made by scripts, animations and state changes
  /// raise dirty flags or notify on their own.
  void notifyTick() {
    // The paint bit is never cleared, so only work still waiting counts.
    final dirty =
        arena.pipelineDirtyMask & (DirtyFlags.style | DirtyFlags.layout) != 0;
    final repaint = animations.takeRepaint();
    if (dirty || liveContent) {
      notifyChanged();
      return;
    }
    if (repaint) notifyRepaint();
  }

  final _Repaints _repaints = _Repaints();

  /// Tells listeners that what the page paints changed while its styles and
  /// layout did not, as a running transform or opacity animation does: a
  /// view paints again without laying out.
  Listenable get repaints => _repaints;

  /// How many times [notifyRepaint] ran. What was painted stays right until
  /// this or [changeCount] moves.
  int repaintCount = 0;

  /// Tells [repaints] listeners that only painting changed.
  void notifyRepaint() {
    if (_disposed) return;
    repaintCount++;
    _repaints.notify();
  }

  /// Marks animated boxes whose computed style lags behind what they paint
  /// for restyling, so the next [pump] brings them up to date before script
  /// reads styles or geometry.
  void commitAnimations() => animations.commit();

  /// How many times [notifyChanged] ran. What was painted stays right until
  /// this moves.
  int changeCount = 0;

  var _disposed = false;

  /// Whether [dispose] ran.
  bool get isDisposed => _disposed;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    scripts?.dispose();
    animations.dispose();
    _repaints.dispose();
    layout.dispose();
    styles.dispose();
    super.dispose();
  }
}

final class _Repaints extends ChangeNotifier {
  void notify() => notifyListeners();
}
