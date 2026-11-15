import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocket;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/foundation.dart';
import 'package:lumide_html_preview/src/canvas/canvas2d.dart';
import 'package:lumide_html_preview/src/fonts/font_clock.dart';
import 'package:lumide_html_preview/src/fonts/page_fonts.dart';
import 'package:lumide_html_preview/src/fonts/page_fonts_host.dart';
import 'package:lumide_html_preview/src/session/arriving_body.dart';
import 'package:lumide_html_preview/src/session/background_timers.dart';
import 'package:lumide_html_preview/src/session/cookie_access.dart';
import 'package:lumide_html_preview/src/session/detached_page.dart';
import 'package:lumide_html_preview/src/session/host_socket.dart';
import 'package:lumide_html_preview/src/session/in_place_parse.dart';
import 'package:lumide_html_preview/src/session/input_handlers.dart';
import 'package:lumide_html_preview/src/session/load_milestone.dart';
import 'package:lumide_html_preview/src/session/load_ticket.dart';
import 'package:lumide_html_preview/src/session/loader_session.dart';
import 'package:lumide_html_preview/src/session/navigation_host.dart';
import 'package:lumide_html_preview/src/session/page_find.dart';
import 'package:lumide_html_preview/src/session/page_head.dart';
import 'package:lumide_html_preview/src/session/page_loader.dart';
import 'package:lumide_html_preview/src/session/page_policy.dart';
import 'package:lumide_html_preview/src/session/platform_clipboard_access.dart';
import 'package:lumide_html_preview/src/session/preview_host.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';
import 'package:lumide_html_preview/src/session/preview_sources.dart';
import 'package:lumide_html_preview/src/session/remote_fetcher.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';
import 'package:lumide_html_preview/src/session/resource_scanner.dart';
import 'package:lumide_html_preview/src/session/session_memory.dart';
import 'package:lumide_html_preview/src/session/shared_images.dart';
import 'package:lumide_html_preview/src/session/staged_page.dart';
import 'package:path/path.dart' as p;

/// One live preview: a document parsed from an HTML file, styled, scripted
/// and laid out, with its scroll position, inspector state and the files it
/// depends on. [reload] replaces the page from new text, keeping the scroll.
class PreviewSession extends ChangeNotifier {
  PreviewSession({
    required this.sources,
    required this.host,
    required String entryPath,
    FontResolver? fonts,
    Future<PlatformFonts?>? platformFonts,
    Map<String, String>? localStorage,
    RemoteFetcher? remote,
    this.cookies,
    this.policy,
    this.blockingTimeout = const Duration(seconds: 8),
    SharedImages? sharedImages,
    PageLoader? loader,
    this.scriptSlice,
    this.taskSlice,
    this.styleSlice,
    this.openWebSocket,
    this.extensions = const [],
    FontClock? fontClock,
    Future<void> Function(String path)? fontLatency,
    this.scriptClock,
  }) : _entryPath = entryPath,
       _fontClock = fontClock ?? WallFontClock(),
       _fontLatency = fontLatency,
       _sharedImages = sharedImages,
       _loader = loader ?? PageLoader(),
       _fonts = fonts ?? FontResolver(),
       _storage = localStorage ?? {},
       controller = HtmlViewportController() {
    find = PageFind(document: () => document, controller: controller);
    controller.addListener(_viewMoved);
    if (remote != null) {
      _remote = RemoteResources(fetcher: remote, onArrived: _resourceArrived);
    }
    if (platformFonts != null) unawaited(_usePlatformFonts(platformFonts));
    _loader.attach(_SessionLoading(this));
  }

  /// How pages are brought in: on this isolate, unless the host passed a
  /// loader that does more.
  final PageLoader _loader;

  /// The rest of the page parsed on this isolate after the first script the
  /// parser waited for, while it is not all in the tree yet.
  InPlaceParse? _inPlace;

  bool get _parsingInPlace => !(_inPlace?.finished ?? true);

  /// Draws pages in the system's fonts as Chrome picks them once they are
  /// read, laying the page on screen out again in them.
  Future<void> _usePlatformFonts(Future<PlatformFonts?> platformFonts) async {
    final fonts = await platformFonts;
    if (fonts == null || _disposed) return;
    _fonts
      ..onChange = _fontsChanged
      ..usePlatformFonts(fonts);
    _fontsChanged();
  }

  var _disposed = false;

  /// The time web fonts are held to.
  final FontClock _fontClock;

  /// The page's clock in milliseconds, for `performance.now()` and `Date`,
  /// when a host drives it, as a tool that settles a page on a virtual
  /// clock does; the wall clock otherwise.
  final double Function()? scriptClock;

  /// How long a font file on disk takes to arrive, when a host wants it to
  /// stand for the network.
  final Future<void> Function(String path)? _fontLatency;

  /// The platform answered late about the fonts of the page's language.
  void _fontsChanged() => _imageLoaded();

  final PreviewSources sources;
  final PreviewHost host;

  /// What `navigator.clipboard` reaches: the system clipboard unless a host
  /// puts its own here, before pages load.
  ClipboardAccess clipboardAccess = const PlatformClipboardAccess();

  /// The host's cookies for web pages; without it `document.cookie` only
  /// remembers what the page itself wrote.
  final CookieAccess? cookies;

  /// The Content-Security-Policy and Referrer-Policy of web pages: told the
  /// `<meta>` policies, asked before inline script runs. Without it every
  /// inline script and style applies.
  final PagePolicy? policy;

  /// How long the first paint waits for stylesheets and scripts in `<head>`
  /// before showing the page without them.
  final Duration blockingTimeout;

  /// Opens a script's `WebSocket` to [url] offering [protocols], as the
  /// host's network does it, through its proxy and with its cookies; unset,
  /// the socket connects over `dart:io` directly.
  final Future<WebSocket> Function(Uri url, List<String> protocols)?
  openWebSocket;

  /// The optional web API groups pages get, such as sockets or IndexedDB;
  /// a group left out is absent, as in a browser without it.
  final List<ScriptExtension> extensions;

  /// How long page scripts may run in one event-loop task before the rest
  /// wait for the next, so input and frames are not held behind all of a
  /// page's scripts; `null` runs them all at once, as a host that reads the
  /// page right after loading it expects.
  final Duration? scriptSlice;

  /// How long one task of page script may run in an event-loop turn before
  /// the interpreter stops it and carries on in the next turn, after frames
  /// and input; the page sees it run to completion. `null` runs each task
  /// to its end at once.
  final Duration? taskSlice;

  /// How long the cascade of a page about to be shown may run in one
  /// event-loop task before it continues in the next; the page is shown
  /// once it is styled. `null` styles it at once.
  final Duration? styleSlice;

  /// The staged page whose cascade runs in slices, and the one whose
  /// cascade finished that way and is shown next.
  StagedPage? _styling;
  StagedPage? _styled;

  /// A stylesheet arrived after the sliced cascade read the sheets.
  var _sheetArrivedWhileStyling = false;

  final HtmlViewportController controller;

  /// Since the view last scrolled or zoomed.
  final Stopwatch _sinceMove = Stopwatch();

  void _viewMoved() {
    // Fixed boxes placed against anchors pick their positions by the view.
    document.layout.setPageScroll(controller.scrollY);
    _sinceMove
      ..reset()
      ..start();
    _sinceScroll
      ..reset()
      ..start();
  }

  /// Since the view last scrolled or zoomed itself, not counting a page
  /// just shown.
  final Stopwatch _sinceScroll = Stopwatch();

  bool _viewScrolling() =>
      _sinceScroll.isRunning &&
      _sinceScroll.elapsed < const Duration(milliseconds: 500);

  bool _viewMoving() =>
      _sinceMove.isRunning &&
      _sinceMove.elapsed < const Duration(milliseconds: 500);
  final SharedImages? _sharedImages;

  /// Told when a page load reaches a milestone: started, committed, first
  /// paint, settled. For the host's own indicators.
  void Function(LoadMilestone milestone)? onLoadMilestone;

  /// Told when work that allocates and frees much memory outside the Dart
  /// heap has just ended: the load settled, a web font was unpacked and
  /// registered, the page let go of its caches or was discarded. Shaping,
  /// decoding and font loading leave their freed blocks with the C
  /// allocator, so a host may hand them back to the system here.
  void Function()? onScratchFreed;

  /// The key the page on screen was loaded with, which a page kept for back
  /// and forward carries. A host renames the page by setting it, as a
  /// fragment link that adds a history entry for the same document does.
  Object? pageKey;
  String _shownEntryPath = '';
  String _shownTitle = '';
  String? _shownFavicon;

  /// Set while a page hears `pagehide`, whose title changes are not the
  /// host's to show.
  var _freezing = false;

  /// What the caches of the page on screen hold now.
  SessionMemory memoryUsage() {
    final shown = document;
    return SessionMemory(
      nodes: shown.arena.length,
      paragraphs: shown.layout.paragraphs.length,
      textPictureBytes: shown.layout.pictures.bytes,
      decodedImageBytes: _images?.decodedBytes ?? 0,
      sharedImageBytes: (_sharedImages ?? SharedImages.instance).bytes,
      keptFileBytes: _remote?.keptBytes ?? 0,
    );
  }

  /// Find in page: search, step through matches, clear.
  late final PageFind find;

  /// How much of what the page asked for has arrived, from `0` to `1`; `1`
  /// when it asked for nothing.
  final ValueNotifier<double> loadProgress = ValueNotifier(1);

  /// The address of the page's icon from its `<link rel="icon">`, or `null`.
  String? faviconUrl;
  final FontResolver _fonts;
  final Map<String, String> _storage;

  String _entryPath;
  String _baseUrl = '';
  RemoteResources? _remote;

  /// A page parsed and waiting for the files that hold back its first
  /// paint; the document shown stays until it is ready.
  StagedPage? _staged;

  /// Whether a load began whose end has not been reported yet, or was.
  var _loadBegun = false;
  var _settledReported = false;

  FluffyDocument? _current;
  ScriptRuntime? _runtime;
  Canvas2dBackend? _canvases;
  PreviewImages? _images;
  InteractionController? _interaction;

  /// The element the page's scripts focused before a view showed the page,
  /// which the view's interaction controller takes when it is hooked.
  int _pendingFocus = DocumentArena.noNode;
  var _created = false;
  var _stylesDirty = false;

  /// Absolute paths the page read, to watch for changes.
  final Set<String> dependencies = {};

  /// The page's `<title>`, or the file name.
  String title = '';

  /// Whether the box-model inspector is picking elements.
  bool inspecting = false;

  /// The element highlighted by the inspector or by the editor cursor.
  int highlightNode = -1;

  /// Reports a click's source position, when a script-free jump is wanted.
  void Function(int offset)? onJumpToSource;

  /// Shows the window fullscreen (`true`) or back to normal (`false`) for a
  /// page's `requestFullscreen()` and `exitFullscreen()`; completes with
  /// whether it did. Without it a page sees no fullscreen support. When the
  /// host leaves fullscreen on its own (Esc), it calls [fullscreenEnded].
  Future<bool> Function(bool on)? onFullscreen;

  /// The window left fullscreen without the page asking, as it does on Esc:
  /// the page's `fullscreenElement` clears and `fullscreenchange` fires.
  void fullscreenEnded() => _runtime?.hostServices.fullscreenLeft();

  /// The document currently shown. A session that has not loaded a page yet
  /// shows an empty one.
  FluffyDocument get document => _current ??= _emptyDocument();

  /// The page that is loading behind the one shown: parsed, waiting for
  /// the files its first paint needs or being styled. `null` when none is.
  FluffyDocument? get stagedDocument => _staged?.document;

  FluffyDocument _emptyDocument() =>
      FluffyDocument(fonts: _fonts, environment: _environmentFor(null))
        ..loadString('');

  var _isDark = false;
  var _darkDefaults = false;
  var _darkCanvas = MediaEnvironment.defaultDarkCanvas;

  /// Whether `prefers-color-scheme: dark` holds for pages.
  bool get isDark => _isDark;

  /// Whether a page that does not colour itself gets light text on a dark
  /// canvas, links and form controls to match.
  bool get darkDefaults => _darkDefaults;

  /// Shows pages dark or light, restyling the page on screen and the one
  /// loading behind it. The view lays the page out again through its
  /// document; the session's own listeners are not told, so a host can call
  /// this as its theme changes while it builds. A page with `matchMedia`
  /// listeners hears of the change on the view's next tick.
  ///
  /// With [darkDefaults] a page that does not colour itself turns dark too,
  /// as a preview inside a dark editor wants. A browser passes `false`: it
  /// tells pages the user prefers dark but leaves their own colours alone.
  ///
  /// [canvas] is what such a page is painted on, the host's own surface;
  /// without it the page gets the `#121212` a browser paints.
  void setDark({
    required bool value,
    bool darkDefaults = true,
    ui.Color? canvas,
  }) {
    final defaults = value && darkDefaults;
    final canvasArgb = switch (canvas) {
      final ui.Color color => 0xFF000000 | (color.toARGB32() & 0xFFFFFF),
      null => MediaEnvironment.defaultDarkCanvas,
    };
    if (_isDark == value &&
        _darkDefaults == defaults &&
        _darkCanvas == canvasArgb) {
      return;
    }
    _isDark = value;
    _darkDefaults = defaults;
    _darkCanvas = canvasArgb;
    for (final page in [_current, _staged?.document]) {
      if (page == null) continue;
      _applyColorScheme(page);
    }
  }

  /// What [document]'s media queries see now, in this session's colours; the
  /// default environment for a session's first page.
  MediaEnvironment _environmentFor(FluffyDocument? document) {
    final current = document?.styles.environment ?? const MediaEnvironment();
    return MediaEnvironment(
      width: current.width,
      height: current.height,
      prefersDark: _isDark,
      darkDefaults: _darkDefaults,
      darkCanvas: _darkCanvas,
    );
  }

  void _applyColorScheme(FluffyDocument document) {
    final environment = _environmentFor(document);
    if (environment == document.styles.environment) return;
    document.setEnvironment(environment);
    if (document.scripts case final ScriptRuntime runtime) {
      runtime.mediaEnvironmentChanged();
    }
    document.notifyChanged();
  }

  FluffyDocument get _document => document;

  /// Maps source offsets to elements and back.
  SourceMap get sourceMap =>
      SourceMap(_document.arena, _document.parsed?.bufferId ?? 0);

  /// The page's script engine. A page with no script and no inline handler
  /// starts without one; asking for it builds it then.
  ScriptRuntime? get runtime {
    if (_created && _runtime == null) _startScripts();
    return _runtime;
  }

  String get entryPath => _entryPath;

  PathResolver get resolver => PathResolver(_entryPath);

  /// Whether the entry path is a web address rather than a file.
  bool get isRemoteDocument => _isWebAddress(_entryPath);

  /// What relative references in the page resolve against: the page's own
  /// address or its `<base href>` for a web page, the entry file otherwise.
  String get baseUrl => _baseUrl;

  static bool _isWebAddress(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// Loads [html], the text of the entry file, replacing the current page.
  ///
  /// The scroll position stays unless [resetScroll] is set, which a
  /// navigation to another page wants, or [scroll] gives a position to
  /// restore. A navigation passes its [entryPath]; the files of the previous
  /// page are then dropped.
  ///
  /// A page that names stylesheets or head scripts not yet fetched replaces
  /// the current one when they are in, or after [blockingTimeout]; until
  /// then the old page stays. Everything else, images, fonts, late sheets,
  /// is applied to the live page as it arrives, and scripts run once.
  ///
  /// A [pageKey] names the page; a loader that keeps pages for back and
  /// forward is offered the page on screen when the new key differs.
  void reload(
    String html, {
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) {
    final ticket = _beginLoad(
      entryPath: entryPath,
      resetScroll: resetScroll,
      scroll: scroll,
      pageKey: pageKey,
    );
    final away = _loader.parse(html);
    if (away == null) {
      _begin(html, null, ticket);
      return;
    }
    unawaited(
      away.then((page) {
        if (_isCurrent(ticket)) _begin(html, page, ticket);
      }),
    );
  }

  /// Loads a page from its [bytes], which [decode] turns into text, as
  /// [reload] does with the decoded text.
  void reloadBytes(
    Uint8List bytes,
    HtmlDecoder decode, {
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) {
    final ticket = _beginLoad(
      entryPath: entryPath,
      resetScroll: resetScroll,
      scroll: scroll,
      pageKey: pageKey,
    );
    _loadBytes(bytes, decode, ticket);
  }

  /// Loads a page while its [body] downloads. The session waits for the
  /// whole body and loads it with [decodeWhole], as [reloadBytes] does; a
  /// loader may take the body over and parse it as it arrives with what
  /// [decoder] makes, starting once [streamAfter] passed.
  void reloadStream(
    Stream<List<int>> body, {
    required HtmlChunkDecoderFactory decoder,
    required HtmlDecoder decodeWhole,
    Duration? streamAfter,
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) {
    final taken = _loader.loadStream(body, (
      decoder: decoder,
      decodeWhole: decodeWhole,
      streamAfter: streamAfter,
      entryPath: entryPath,
      resetScroll: resetScroll,
      scroll: scroll,
      pageKey: pageKey,
    ));
    if (taken) return;
    final ticket = _beginLoad(
      entryPath: entryPath,
      resetScroll: resetScroll,
      scroll: scroll,
      pageKey: pageKey,
    );
    final arriving = ArrivingBody();
    _arriving = arriving;
    void ended() {
      if (!identical(_arriving, arriving) || !_isCurrent(ticket)) return;
      _arriving = null;
      _loadBytes(arriving.takeBytes(), decodeWhole, ticket);
    }

    arriving.listen(body, onEnded: ended);
  }

  /// What the session's documents made of the sheets they read, kept from
  /// one load to the next.
  final SheetTexts _sheetTexts = SheetTexts(keep: SheetCache.shared.kept);

  /// A body [reloadStream] waits for, until it is all here.
  ArrivingBody? _arriving;

  /// Bumped by every reload, so a parse that comes back after a newer
  /// reload, or after [dispose], is dropped.
  var _reloadGeneration = 0;

  bool _isCurrent(LoadTicket ticket) =>
      ticket.generation == _reloadGeneration && !_disposed;

  /// Begins a load that replaces the page on screen: the page on screen
  /// goes quiet and a page still waiting to be shown is dropped.
  LoadTicket _beginLoad({
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) {
    final leavingIdle = _isIdle;
    _quietCurrent();
    if (entryPath != null) {
      _entryPath = entryPath;
      _beginPage();
    }
    _abandonStaged();
    dependencies.clear();
    _loader.loadStarted();
    return LoadTicket(
      generation: ++_reloadGeneration,
      leavingIdle: leavingIdle,
      resetScroll: resetScroll,
      scroll: scroll,
      key: pageKey,
    );
  }

  /// Whether the page on screen has everything it asked for, so a page
  /// replacing it may be kept for back and forward.
  bool get _isIdle =>
      _created &&
      _filesIdle &&
      _arriving == null &&
      !_loader.isLoading &&
      !_parsingInPlace;

  /// A load started that replaces the page on screen: its timers,
  /// animation frames, observers and layout ahead of the view stop, so the
  /// frames until the next page shows are not spent on it. A frame of the
  /// old page held wiki's reload 37 ms while its sheet arrived.
  void _quietCurrent() {
    if (!_created) return;
    _runtime?.leave();
    _document.isLeaving = true;
  }

  /// Decodes and parses [bytes] where the loader says, and stages the page.
  void _loadBytes(Uint8List bytes, HtmlDecoder decode, LoadTicket ticket) {
    final away = _loader.parseBytes(bytes, decode);
    if (away == null) {
      _begin(decode(bytes), null, ticket);
      return;
    }
    unawaited(
      away.then((page) {
        if (!_isCurrent(ticket)) return;
        _begin(page?.text ?? decode(bytes), page, ticket);
      }),
    );
  }

  /// Sheets the parser added to the page on screen go in after the others,
  /// restyling what is styled; a page whose cascade has sheets after them
  /// reads all of them again.
  void _sheetsParsed(FluffyDocument document, List<int> sheets) {
    if (sheets.isEmpty) return;
    _refuseStyles(document, sheets);
    if (_stylesDirty || !document.addParsedSheets(sheets)) {
      _styleSheetsChanged();
      return;
    }
    _queueFontFaces(document.fontFaces);
  }

  /// Styles what the parse of a page parsed here added, as far as a first
  /// pass styles a page parsed whole, and starts the fonts those styles
  /// name, so they load before the first paint as for the page parsed
  /// whole.
  void _styleParsedInPlace(FluffyDocument document) {
    document.styles.resolveDirty();
    if (document.animations.afterStyle()) document.styles.resolveDirty();
    _loadUsedFonts();
  }

  /// Styles a slice of [budget] of what a piece of the page parsed here
  /// brought, with the sheets read again first when that piece's sheets
  /// could not be added to the others, and once all of it is styled starts
  /// the fonts it names. Returns whether it is all styled.
  bool _styleGrowth(FluffyDocument document, Duration budget) {
    if (!identical(document, _document)) return true;
    // A sheet change due is applied first, once its sheets were read ahead.
    final scriptBusy = _runtime?.isBusy ?? false;
    if (_stylesDirty && !scriptBusy) _sheetChangesDue();
    if (_stylesDirty) return false;
    if (!document.styles.restyleSlice(budget)) return false;
    if (document.animations.afterStyle()) document.styles.resolveDirty();
    _loadUsedFonts();
    return true;
  }

  /// Whether [document], on screen with a size, has changes its layout has
  /// not taken in yet.
  bool _layoutOwed(FluffyDocument document) {
    if (!identical(document, _document) || !_created) return false;
    final environment = document.styles.environment;
    if (environment.width <= 0 || environment.height <= 0) return false;
    return document.arena.pipelineDirtyMask & DirtyFlags.layout != 0;
  }

  /// Lays [document] out further down past what was laid out, a screen at
  /// a time until [budget] is used and at least once, as idle layout does.
  /// Returns whether nothing is left to lay out now: all is laid out, or a
  /// change waits for a frame.
  bool _layOutAhead(FluffyDocument document, Duration budget) {
    if (!identical(document, _document) || !_created) return true;
    final screen = document.layout.viewportHeight;
    if (screen <= 0) return true;
    final clock = Stopwatch()..start();
    while (true) {
      if (document.layoutAhead(screen) == null) return true;
      if (!document.hasEstimates) return true;
      if (clock.elapsed >= budget) return false;
    }
  }

  /// Lays [document] out down to a little past the view, as a frame does.
  void _layOutView(FluffyDocument document) {
    final environment = document.styles.environment;
    document.pump(
      environment.width,
      environment.height,
      visibleBottom: controller.scrollY + environment.height,
    );
  }

  /// The page on screen grew from [first] on, with [scripts] among the new
  /// nodes: the script engine takes them, and starts for the first script
  /// or inline handler of a page that had none.
  void _parsedMore(int first, List<int> scripts) {
    final runtime = _runtime;
    if (runtime != null) {
      runtime.documentGrew(first, scripts);
      return;
    }
    final needsScripts = scripts.isNotEmpty || _pageNeedsScripts(_document);
    if (needsScripts) _startScripts();
  }

  /// Takes the title of [document] once it has one.
  bool _retitle(FluffyDocument document) {
    final found = _titleOf(document);
    if (found == null) return false;
    if (found == title) return true;
    title = found;
    if (identical(_current, document)) _shownTitle = found;
    host.titleChanged(found);
    return true;
  }

  /// The whole page is parsed and in the tree.
  void _parsingDone({required bool declarativeShadow}) {
    final document = _document;
    if (document.restyleInSlices) {
      document
        ..restyleInSlices = false
        ..styles.styleOnDemand = true;
    }
    if (declarativeShadow) {
      final arena = document.arena;
      arena.shadow.adoptDeclarative(0);
      arena.markDirty(0, DirtyFlags.all);
      document.notifyChanged();
      // The sheets of the shadow roots join the cascade.
      _styleSheetsChanged();
    }
    // The end of a page parsed here once it was shown, for a host that
    // styles in one go.
    if (styleSlice == null && identical(_inPlace?.document, document)) {
      _styleParsedInPlace(document);
    }
    // A head parsed after a script may name the icon; a page from disk
    // reads the sheets parsed after its first script too.
    faviconUrl ??= _iconOf(document, _baseUrl);
    if (!isRemoteDocument) {
      dependencies.addAll(
        document.dependencies.map(
          (href) => resolver.resolve(href, from: _entryPath),
        ),
      );
    }
    _runtime?.parsingDone();
    _checkSettled();
  }

  /// Stages the page, parsed already when [page] is given, and shows it now
  /// or once what its first paint waits for is in.
  void _begin(String html, ParsedHtml? page, LoadTicket ticket) =>
      _show(_stage(html, ticket, page: page));

  /// Makes [staged] the page waiting to be shown, and shows it now when
  /// what its first paint waits for is in.
  void _show(StagedPage staged) {
    _staged = staged;
    _updateProgress();
    _milestone(LoadMilestone.started);
    if (_gateOpen(staged)) {
      _commit(staged);
      return;
    }
    staged.timeout = Timer(blockingTimeout, () => _commit(staged));
  }

  /// Shows the page that is waiting for its stylesheets and scripts now,
  /// with what has arrived, for a host whose user pressed stop.
  void stopWaiting() {
    final staged = _staged;
    if (staged != null) _commit(staged);
  }

  void _abandonStaged() {
    _arriving?.cancel();
    _arriving = null;
    _inPlace?.cancel();
    _inPlace = null;
    _loader.abandon();
    _staged?.dispose();
    _staged = null;
    _styling = null;
    _styled = null;
  }

  void _updateProgress() {
    final remote = _remote;
    if (remote == null) return;
    final total = remote.requestedCount;
    loadProgress.value = switch (total) {
      0 => 1.0,
      _ => remote.arrivedCount / total,
    };
  }

  /// Gives the page a file the host already downloaded, such as the picture
  /// that is the whole document, so it is not fetched again.
  void seedResource(String url, Uint8List bytes) => _remote?.seed(url, bytes);

  void _milestone(LoadMilestone milestone) {
    _loader.milestone(milestone);
    onLoadMilestone?.call(milestone);
  }

  /// Parses [html] into a document of its own, or lets [fill] parse it,
  /// requests every file it names and, for a web page, the page's icon and
  /// title are known from here on.
  StagedPage _stage(
    String html,
    LoadTicket ticket, {
    ParsedHtml? page,
    StageFill? fill,
  }) {
    _pageFonts.beginLoad();
    final here = Stopwatch()..start();
    _settledReported = false;
    _loadBegun = true;
    final baseUrl = _documentBase(html);
    _fonts.documentLang = _documentLang(html);
    _announcePolicies(html);
    if (isRemoteDocument) _loader.headRead(html, baseUrl);
    late final PreviewImages images;
    images = PreviewImages(
      sources: sources,
      resolver: resolver,
      remoteUrlOf: (source) => _remoteUrl(source, baseUrl),
      allowLocal: !isRemoteDocument,
      onLoaded: () => _imageLoaded(images),
      onRedecoded: _imageRedecoded,
      fonts: _fonts,
      remote: _remote,
      shared: _sharedImages,
    );
    final document = FluffyDocument(
      fonts: _fonts,
      replacedSizes: images,
      environment: _environmentFor(_current),
      sheetTexts: _sheetTexts,
    );
    images.document = document;
    // Once shown, a restyle runs over the view's frames as the cascade of
    // the page being staged does over tasks.
    document
      ..restyleSlice = styleSlice
      ..onBudget = ((exceeded) => host.report(exceeded.message, isError: true))
      ..styleAttributeJudge = _styleAttributeJudge();
    document.resolveStyleSheet = (href) =>
        _readText(href, from: baseUrl, destination: 'style');
    final blocking = <String>[];
    SlicedHtml? sliced;
    switch ((page, fill)) {
      case (final ParsedHtml parsedPage, _):
        document.adoptParsed(parsedPage);
      case (null, final StageFill filling):
        blocking.addAll(filling(document, images, baseUrl));
      case (null, null):
        // Parsed as far as the first script the parser waits for; the rest
        // follows as the scripts run, once the page is shown.
        final parse = document.beginParse(StringSourceText(html));
        if (!parse.isComplete) sliced = parse;
    }
    final result = document.parsed;
    if (result != null) _refuseStyles(document, result.styleNodes);
    final scanned = switch (result) {
      final HtmlParseResult parsed when fill == null || _remote == null =>
        _scanFiles(document, parsed, html, sliced),
      _ => null,
    };
    if (_remote != null && scanned != null && fill == null) {
      blocking.addAll(_requestFiles(document, scanned, images, baseUrl));
    }
    if (_remote == null && scanned != null) _preloadLocal(scanned, images);
    if (sliced != null && _remote != null && scanned != null) {
      // The sheets below the script are not in the tree yet: they download
      // now, and those of the head hold the first paint, as they would for
      // the page parsed whole.
      for (final (:reference, :inHead) in scanned.stylesheets) {
        final address = _requestFile(reference, baseUrl, destination: 'style');
        if (inHead && address != null) blocking.add(address);
      }
    }
    if (sliced != null) {
      _inPlace = InPlaceParse(
        session: _SessionLoading(this),
        document: document,
        parse: sliced,
        slice: scriptSlice,
        settle: switch (styleSlice) {
          null => null,
          _ => (
            prepareSheet: document.prepareSheet,
            addSheets: (sheets) => _sheetsParsed(document, sheets),
            restyle: (budget) => _styleGrowth(document, budget),
            layoutOwed: () => _layoutOwed(document),
            layOut: () => _layOutView(document),
            layOutAhead: (budget) => _layOutAhead(document, budget),
          ),
        },
      );
      // The view's frames style in slices too until the page is all in, and
      // every restyle styles all it reaches: done a slice at a time, nothing
      // need wait for layout to reach it and style it there one by one.
      if (styleSlice != null) {
        document
          ..restyleInSlices = true
          ..styles.styleOnDemand = false;
      }
    }
    faviconUrl = _iconOf(document, baseUrl);
    final pageTitle = _titleOf(document);
    title = pageTitle ?? _fallbackTitle();
    if (pageTitle != null) host.titleChanged(pageTitle);
    _loader.parsed(here.elapsed);
    final staged = StagedPage(
      document: document,
      images: images,
      baseUrl: baseUrl,
      entryPath: _entryPath,
      blockingScripts: blocking,
      ticket: ticket,
    );
    // Asking for the sheets is how the resolver starts their downloads.
    if (fill != null) document.missingSheets();
    return staged;
  }

  /// A tag below the first script that may name a file.
  static final RegExp _namesFile = RegExp(
    r'<(script|link|img)[\s/>]',
    caseSensitive: false,
  );

  /// What the markup of a staged page names. A page [sliced] stopped at a
  /// script is read whole into an arena of its own, as a browser's preload
  /// scanner reads past the scripts its parser waits for, so the files
  /// below them download side by side as they do for a page parsed whole;
  /// unless no tag that names a file follows the script.
  ScannedPage _scanFiles(
    FluffyDocument document,
    HtmlParseResult result,
    String html,
    SlicedHtml? sliced,
  ) {
    final namesMore =
        sliced != null && html.indexOf(_namesFile, sliced.parsedLength) >= 0;
    if (!namesMore) return scanPage(document.arena, result);
    final ahead = DocumentArena(document.arena.atoms, capacity: 4096);
    return scanPage(ahead, HtmlParser(ahead).parse(StringSourceText(html)));
  }

  /// Starts every download the markup asks for, all at once: sheets and
  /// their imports, preloads, scripts and pictures. Returns the addresses
  /// of the scripts the parser would stop at in `<head>`.
  List<String> _requestFiles(
    FluffyDocument document,
    ScannedPage scanned,
    PreviewImages images,
    String baseUrl,
  ) {
    final remote = _remote;
    if (remote == null) return const [];
    // Asking for the sheets is how the resolver starts their downloads.
    document.missingSheets();
    for (final (:reference, :destination) in scanned.preloads) {
      final address = _remoteUrl(reference, baseUrl);
      if (address != null) remote.request(address, destination: destination);
      if (destination == 'font') _pageFonts.preload(reference);
    }
    for (final src in scanned.scripts) {
      final address = _remoteUrl(src, baseUrl);
      if (address == null) continue;
      _loader.scriptRequested(
        address,
        module: scanned.moduleScripts.contains(src),
      );
      remote.request(address, destination: 'script');
    }
    for (final src in scanned.images) {
      images.preload(src);
    }
    return [
      for (final src in scanned.blockingScripts)
        if (_remoteUrl(src, baseUrl) case final String address) address,
    ];
  }

  /// Starts the download of a file a page names, a font's too, and returns
  /// its web address.
  String? _requestFile(
    String reference,
    String baseUrl, {
    required String destination,
  }) {
    final address = _remoteUrl(reference, baseUrl);
    if (destination == 'font') _pageFonts.preload(reference);
    final remote = _remote;
    if (remote == null || address == null) return null;
    remote.request(address, destination: destination);
    return address;
  }

  /// Starts the fonts the markup of a page read from disk preloads, so their
  /// time counts from the start of the page, and its pictures, so layout
  /// only reads their sizes.
  void _preloadLocal(ScannedPage scanned, PreviewImages images) {
    for (final (:reference, :destination) in scanned.preloads) {
      if (destination == 'font') _pageFonts.preload(reference);
    }
    for (final src in scanned.images) {
      images.preload(src);
    }
  }

  /// Whether what a staged page waits for has arrived: its render-blocking
  /// stylesheets and imports, and the head scripts.
  bool _gateOpen(StagedPage page) {
    if (page.sheetsParsing > 0) return false;
    if (_loader.holdsFirstPaint(page)) return false;
    final remote = _remote;
    if (remote == null) return true;
    for (final sheet in page.document.missingSheets()) {
      if (!sheet.blocking) continue;
      final address = _remoteUrl(sheet.href, page.baseUrl);
      // A local file that is missing will not come.
      if (address == null) continue;
      if (!remote.isSettled(address)) return false;
    }
    for (final address in page.blockingScripts) {
      if (!remote.isSettled(address)) return false;
    }
    return true;
  }

  /// Shows [staged] if it still waits and what its first paint waits for
  /// is in now.
  void _reconsider(StagedPage staged) {
    final waiting = identical(_staged, staged) && !identical(_styling, staged);
    if (waiting && _gateOpen(staged)) _commit(staged);
  }

  /// Shows [staged]: styles it, starts its scripts and swaps it in for the
  /// page on screen.
  void _commit(StagedPage staged) {
    if (!identical(_staged, staged)) return;
    if (styleSlice case final slice? when !identical(_styled, staged)) {
      if (identical(_styling, staged)) return;
      staged.timeout?.cancel();
      _styling = staged;
      _sheetArrivedWhileStyling = false;
      _styleSlice(staged, slice);
      return;
    }
    _staged = null;
    staged.timeout?.cancel();
    final ticket = staged.ticket;
    final previousScroll = controller.scrollY;
    _leaveCurrent(ticket.key, idle: ticket.leavingIdle);
    pageKey = ticket.key;
    _shownEntryPath = staged.entryPath;
    _shownTitle = title;
    _shownFavicon = faviconUrl;
    _baseUrl = staged.baseUrl;
    _current = staged.document;
    _images = staged.images;
    _created = true;
    // A page that just appeared is about to be scrolled, as a page that
    // moves is: its restyles are cut over frames and its observers wait
    // for them for a while, so the first wheel turns are not held; its
    // script tasks run on, which cutting short held flask's load 13 ms.
    _sinceMove
      ..reset()
      ..start();
    _create(staged);
    // A page still arriving goes on growing now that it is shown, as does
    // one parsed here up to a script that has nothing to wait for.
    _loader.pageShown(staged);
    _inPlace?.shown(staged.document);
    _updateProgress();
    find.refresh();
    controller.updateExtent(
      controller.contentHeight,
      controller.viewportHeight,
    );
    switch ((ticket.scroll, ticket.resetScroll)) {
      case (final double wanted, _):
        controller.restoreScroll(wanted);
      case (_, true):
        controller.scrollTo(0);
      // The rest of a page still parsed here may not be tall enough yet.
      case _ when _parsingInPlace:
        controller.restoreScroll(previousScroll);
      case _:
        controller.scrollTo(previousScroll);
    }
    staged.document.onFirstPaint = () {
      _pageFonts.pageDrawn();
      // Script and layout have run; their elements may use more fonts.
      _loadUsedFonts();
      _milestone(LoadMilestone.firstPaint);
    };
    notifyListeners();
    _milestone(LoadMilestone.committed);
    if (_sheetArrivedWhileStyling) {
      _sheetArrivedWhileStyling = false;
      _styleSheetsChanged();
    }
    _checkSettled();
  }

  /// Styles [staged] for one slice and shows it once it is styled; until
  /// then input and frames of the page on screen run between slices.
  void _styleSlice(StagedPage staged, Duration slice) {
    if (!identical(_staged, staged)) {
      if (identical(_styling, staged)) _styling = null;
      return;
    }
    if (!staged.document.applyStylesSlice(slice)) {
      Timer.run(() => _styleSlice(staged, slice));
      return;
    }
    _styling = null;
    _styled = staged;
    _commit(staged);
  }

  /// Reports the end of the load once every file arrived and the scripts ran.
  void _checkSettled() {
    if (_settledReported || !_loadBegun || !_created) return;
    if (_staged != null || _arriving != null || _loader.isLoading) return;
    if (_parsingInPlace) return;
    final remote = _remote;
    if (remote != null && remote.requestedCount != remote.arrivedCount) return;
    if (_stylesDirty || _sheetsParsing > 0) return;
    if (!(_runtime?.isDocumentComplete ?? true)) return;
    _settledReported = true;
    _milestone(LoadMilestone.settled);
    onScratchFreed?.call();
  }

  /// A file finished downloading, or failed. Before the page is shown it may
  /// be the last one the first paint waits for; afterwards a stylesheet is
  /// added to the page and the rest is picked up where it is used.
  void _resourceArrived(String url, String destination) {
    _loader.fileArrived(url, destination);
    if (!_created && _staged == null) return;
    _updateProgress();
    final staged = _staged;
    if (staged != null) {
      if (identical(_styling, staged)) {
        if (destination == 'style') _sheetArrivedWhileStyling = true;
        return;
      }
      // A sheet the first paint waits on alone is parsed here: the hop
      // would only hold the paint longer.
      if (destination == 'style' && !_gateOpen(staged)) {
        _parseAhead(staged, url);
      }
      if (_gateOpen(staged)) _commit(staged);
      return;
    }
    if (destination == 'style') _sheetArrived(url);
    _loadUsedFonts();
    _checkSettled();
  }

  /// Sheets parsed off the main isolate that have not come back yet.
  var _sheetsParsing = 0;

  /// A stylesheet arrived for a page not shown yet: a loader may parse it
  /// somewhere else while the page's other files come, and the page is
  /// styled once it is back, so styling the page for its first paint adopts
  /// the sheet instead of parsing it.
  void _parseAhead(StagedPage staged, String url) {
    final ahead = _loader.parseSheetAhead(
      () => staged.document.preparedLinkedSheet(
        (href) => _remoteUrl(href, staged.baseUrl) == url,
      ),
    );
    if (ahead == null) return;
    staged.sheetsParsing++;
    unawaited(
      ahead.then((_) {
        staged.sheetsParsing--;
        if (!identical(_staged, staged) || identical(_styling, staged)) return;
        if (_gateOpen(staged)) _commit(staged);
      }),
    );
  }

  /// A stylesheet arrived for the page on screen: a loader may parse it
  /// somewhere else first, so reading the page's sheets again only adopts
  /// it.
  void _sheetArrived(String url) {
    final document = _document;
    final ahead = _loader.parseSheetAhead(
      () => document.preparedLinkedSheet(
        (href) => _remoteUrl(href, _baseUrl) == url,
      ),
    );
    if (ahead == null) {
      _styleSheetsChanged();
      return;
    }
    _sheetsParsing++;
    unawaited(
      ahead.then((_) {
        _sheetsParsing--;
        if (!_created || !identical(_document, document)) return;
        _styleSheetsChanged();
      }),
    );
  }

  /// Builds what the page needs to run: the script runtime, the canvas
  /// backend, the fonts. The sheets are applied here, with every file that
  /// is in.
  void _create(StagedPage staged) {
    final document = staged.document;
    final pathResolver = resolver;
    if (!identical(_styled, staged)) document.applyStyles();
    _styled = null;
    _queueFontFaces(document.fontFaces, newPage: true);
    document.scriptsForEvent = _scriptsForEvent;
    final parsedBefore = document.arena.length;
    // A page still parsed here on a host that styles in slices is laid out
    // as far as it is now, before its parse goes on, so the frames that come
    // while its pieces are styled keep that layout instead of styling them.
    final environment = document.styles.environment;
    final layOutFirst =
        _inPlace != null &&
        document.restyleInSlices &&
        environment.width > 0 &&
        environment.height > 0;
    if (layOutFirst) {
      document.pump(
        environment.width,
        environment.height,
        visibleBottom: environment.height,
      );
    }
    if (_pageNeedsScripts(document)) _startScripts();
    // The sheets were applied when the document loaded; only a script that
    // changed one needs them read again.
    if (_stylesDirty) _applySheetChanges();
    // The scripts let the parse of a page parsed here go on: what it added
    // is styled now as far as a first pass styles a page parsed whole, so
    // the fonts it names start before the first paint; a host that styles
    // in slices has the parse style each piece in slices instead.
    final grewHere = document.arena.length > parsedBefore;
    if (_inPlace != null && grewHere && styleSlice == null) {
      _styleParsedInPlace(document);
    }
    if (isRemoteDocument) return;
    dependencies
      ..addAll(
        document.dependencies.map(
          (href) => pathResolver.resolve(href, from: _entryPath),
        ),
      )
      ..add(_entryPath);
  }

  /// The element under a viewport point of a page no view shows, for
  /// `document.elementFromPoint`: laid out as far as the point first.
  int _hitWithoutView(FluffyDocument document, double x, double y) {
    _flushSheetChanges();
    final layout = document.layout;
    final scrollY = controller.scrollY;
    document.pump(
      layout.viewportWidth,
      layout.viewportHeight,
      visibleBottom: scrollY + y,
    );
    return HitTester(layout).hitTest(x, y, scrollY: scrollY);
  }

  /// Whether the page needs a script engine from the start: it has a script
  /// element, or an attribute named like an inline handler that more than
  /// input runs. An atom that only looks like one costs an engine that was
  /// not needed; input handlers alone build it on the first event that
  /// meets one, see [_scriptsForEvent].
  bool _pageNeedsScripts(FluffyDocument document) {
    if (document.parsed?.scriptNodes.isNotEmpty ?? false) return true;
    final atoms = document.arena.atoms;
    for (var atom = 0; atom < atoms.length; atom++) {
      final name = atoms.resolve(atom);
      final isHandler = name.length > 2 && name.startsWith('on');
      if (isHandler && !InputHandlers.waitsForInput(name)) return true;
    }
    return false;
  }

  /// The script engine for an event on a page that has none yet, built now
  /// when the event reaches an inline handler: gnu.org built one for a
  /// single `onfocus` on every load.
  ScriptHost? _scriptsForEvent(DomEvent event) {
    if (!_created || _runtime != null) return _runtime;
    if (!InputHandlers.reached(_document.arena, event)) return null;
    _startScripts();
    return _runtime;
  }

  /// Builds the script engine and the canvas backend for the page and runs
  /// its scripts.
  void _startScripts() {
    final document = _document;
    final images = _images;
    if (images == null) return;
    _loader.scriptsStarting();
    final scriptClock = Stopwatch()..start();
    final runtime = ScriptRuntime(
      arena: document.arena,
      environment: _SessionEnvironment(this),
      clock: this.scriptClock,
      styles: document.styles,
      baseUrl: switch (isRemoteDocument) {
        true => _entryPath,
        false => Uri.file(_entryPath).toString(),
      },
      extensions: extensions,
      hostServices: HostServices(
        socketConnector: _socketConnector(),
        cookies: _SessionCookies(this),
        clipboard: clipboardAccess,
      ),
    );
    _runtime = runtime;
    document.scripts = runtime;
    _flushViolations(runtime);
    runtime
      ..allowsInlineScript = _inlineScriptJudge(document.arena)
      ..evalDirective = _evalJudge()
      ..onConsole = host.console
      ..onReport = ((message, {required isError}) =>
          host.report(message, isError: isError))
      ..onChanged = document.notifyChanged
      ..hostWorkMicros = (() => document.styleMicros + document.layoutMicros)
      ..onHiddenTimerSet = _backgroundTimers.poke
      ..scriptSlice = scriptSlice
      ..taskSlice = taskSlice
      // The turns between two frames share one slice while the view
      // scrolls.
      ..frameShare = taskSlice
      // A slice ends a turn only while the page scrolls or zooms, when a
      // frame behind it would show; a page loading unwatched runs its
      // tasks on.
      ..turnWanted = _viewScrolling
      ..runsTasksBetweenFrames = true
      ..onDocumentComplete = _checkSettled
      ..beforeLoad = ((fire) => _loadAfterPictures(runtime, images, fire))
      ..onStyleSheetsChanged = _styleSheetsChanged
      ..onTitleChanged = _titleChanged
      ..onFocusRequest = _focusRequested
      ..onClickRequest = ((node) {
        final interaction = _interaction;
        if (interaction == null) return false;
        interaction.clickNode(node);
        return true;
      })
      ..onSubmitRequest = ((node) => _submitForm(node, DocumentArena.noNode))
      ..activeElement = (() => _interaction?.focused ?? _pendingFocus)
      ..focusDelegate = ((root, {autofocusOnly = false}) =>
          _interaction?.focusDelegate(root, autofocusOnly: autofocusOnly) ??
          DocumentArena.noNode)
      ..hitTest = ((x, y) =>
          _interaction?.hitTest(x, y, controller.scrollY) ??
          _hitWithoutView(document, x, y))
      ..resolveScript = _readScript
      ..resolveModule = _readModule
      ..loadScriptAsync = _scriptLoader(runtime, module: false)
      ..loadModuleAsync = _scriptLoader(runtime, module: true);
    runtime.fonts.host = PageFontsHost(_pageFonts, () {
      // A style a script just added counts, as it does in a browser.
      _flushSheetChanges();
      return _document.fontFaces;
    });
    runtime.window
      ..fetchHandler = _fetch
      ..fetchSyncHandler = ((url, method, body, headers) => _fetchLocal(url))
      ..onLocalStorageChanged = null;
    images.blobBytes = (url) => runtime.network.data.blobUrls[url]?.bytes;
    final canvases = Canvas2dBackend(
      runtime: runtime,
      fonts: _fonts,
      images: images,
      requestPaint: document.notifyChanged,
    )..install();
    _canvases = canvases;
    images.canvasLayerOf = canvases.surfaceOf;
    runtime.onImageSource = (node, source) {
      final loading = images.whenLoaded(source);
      unawaited(
        loading.then((ok) {
          if (!_created || _runtime != runtime) return;
          runtime.fireEvent(node, switch (ok) {
            true => 'load',
            false => 'error',
          });
        }),
      );
    };
    runtime
      ..loadLocalStorage(_storage)
      ..setVisible(visible: _pageVisible);
    final result = document.parsed;
    final resume =
        _loader.parserResumer(document) ?? _inPlace?.resumerOf(document);
    runtime.onParserUnblocked = resume;
    if (result != null) {
      runtime.runDocument(result, parsing: resume != null);
    }
    _loader.scriptRan(scriptClock.elapsed);
  }

  /// Starts a new page's files: those of the last one are forgotten.
  void _beginPage() {
    _remote?.beginPage();
    _loader.pageBegins();
  }

  /// The text of a script the page names, when it is at hand; one a loader
  /// compiles somewhere else goes through [_scriptLoader].
  String? _readScript(String src) {
    final address = _remoteUrl(src, _baseUrl);
    final elsewhere =
        _remote != null &&
        address != null &&
        _loader.compilesElsewhere(address);
    if (elsewhere) return null;
    return _readText(src, from: _baseUrl, destination: 'script');
  }

  /// The text of a module file at hand, which a module script may use only
  /// when it was sent as JavaScript.
  String? _readModule(String src) {
    final address = _remoteUrl(src, _baseUrl);
    final remote = _remote;
    if (remote != null &&
        address != null &&
        remote.isRefusedAsModule(address)) {
      return null;
    }
    return _readScript(src);
  }

  /// How a script that is not at hand is fetched: through the page's file
  /// cache, so a file the preload scan started is not asked for twice. The
  /// loader may compile it somewhere else, as a [module] or a classic
  /// script, before it is handed over.
  void Function(String, void Function(String?))? _scriptLoader(
    ScriptRuntime runtime, {
    required bool module,
  }) {
    final remote = _remote;
    if (remote == null) return null;
    void hand(void Function(String?) done, String? text) {
      final clock = Stopwatch()..start();
      done(text);
      _loader.scriptRan(clock.elapsed);
      _checkSettled();
    }

    return (src, done) {
      final address = _remoteUrl(src, _baseUrl);
      if (address == null) {
        done(null);
        return;
      }
      final destination = switch (module) {
        true => 'module',
        false => 'script',
      };
      unawaited(
        remote.fetch(address, destination: destination).then((bytes) async {
          if (!_created || _runtime != runtime) return;
          final compiling = switch (bytes) {
            final Uint8List loaded => _loader.compile(
              address,
              loaded,
              module: module,
              lazyThreshold: runtime.vm.lazyBodyThreshold,
            ),
            null => null,
          };
          if (bytes == null || compiling == null) {
            hand(done, switch (bytes) {
              final Uint8List loaded => utf8.decode(
                loaded,
                allowMalformed: true,
              ),
              null => null,
            });
            return;
          }
          final compiled = await compiling;
          if (!_created || _runtime != runtime) return;
          switch (compiled) {
            case final CompiledScript code:
              runtime.adoptCompiled(code);
              hand(done, code.source);
            case null:
              // It does not compile: here it reports its error to the page.
              hand(done, utf8.decode(bytes, allowMalformed: true));
          }
        }),
      );
    };
  }

  /// How a script's `WebSocket` connects: through the host's network when
  /// it gives one, over `dart:io` otherwise, and not at all for a local
  /// file.
  HostSocketConnector? _socketConnector() => switch ((_remote, openWebSocket)) {
    (null, _) => null,
    (_, null) => IoHostSocket.connect,
    (_, final open?) => (url, protocols) async => IoHostSocket.over(
      await open(Uri.parse(url), protocols),
    ),
  };

  Uri? get _cookieScope => switch (isRemoteDocument) {
    true => Uri.tryParse(_entryPath),
    false => null,
  };

  String? _readCookies() {
    final access = cookies;
    final page = _cookieScope;
    if (access == null || page == null) return null;
    return access.cookiesFor(page);
  }

  bool _writeCookie(String cookie) {
    final access = cookies;
    final page = _cookieScope;
    if (access == null || page == null) return false;
    access.setCookie(page, cookie);
    return true;
  }

  static final RegExp _metaTag = RegExp(r'<meta\b[^>]*>', caseSensitive: false);
  static final RegExp _metaAttribute = RegExp(
    r'''\b(http-equiv|name|content)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );

  /// Tells [policy] the Content-Security-Policy and Referrer-Policy the
  /// page's head declares, read from the text so they are in force before
  /// any file of the page, or any hint, is requested.
  void _announcePolicies(String html) {
    final receiver = policy;
    _stopObserving();
    if (receiver == null || !isRemoteDocument) return;
    final page = Uri.tryParse(_entryPath);
    if (page == null) return;
    _observedPage = page;
    _pendingViolations.clear();
    receiver.observeViolations(page, _observeViolation);
    for (final tag in _metaTag.allMatches(headOf(html))) {
      final attributes = <String, String>{};
      for (final match in _metaAttribute.allMatches(tag.group(0) ?? '')) {
        attributes[(match.group(1) ?? '').toLowerCase()] =
            match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      }
      final content = attributes['content'];
      if (content == null) continue;
      final equiv = attributes['http-equiv']?.toLowerCase();
      final name = attributes['name']?.toLowerCase();
      if (equiv == 'content-security-policy') {
        receiver.declareContentSecurityPolicy(page, content);
      }
      if (name == 'referrer') receiver.declareReferrerPolicy(page, content);
    }
  }

  /// Asks [policy] whether an inline script of the page may run; `null`
  /// when every one may.
  bool Function(int node, String source)? _inlineScriptJudge(
    DocumentArena arena,
  ) {
    final judge = policy;
    if (judge == null || !isRemoteDocument) return null;
    final page = Uri.tryParse(_entryPath);
    if (page == null) return null;
    final nonce = arena.atoms.intern('nonce');
    return (node, source) {
      _violationTarget = node;
      if (arena.tagAtom[node] != Atoms.script) {
        return judge.allowsScriptAttribute(page, source);
      }
      return judge.allowsInlineScript(
        page,
        source,
        nonce: arena.attribute(node, nonce),
      );
    };
  }

  /// Asks [policy] whether a `style` attribute of the page applies, once
  /// for each text, and reports a refusal; `null` when every one applies.
  bool Function(int node, String text)? _styleAttributeJudge() {
    final judge = policy;
    if (judge == null || !isRemoteDocument) return null;
    final page = Uri.tryParse(_entryPath);
    if (page == null || !judge.judgesStyleAttributes(page)) return null;
    final decided = <String, bool>{};
    return (node, text) {
      if (decided[text] case final known?) return known;
      if (decided.length > 1024) decided.clear();
      _violationTarget = node;
      final allowed = judge.allowsStyleAttribute(page, text);
      if (!allowed) {
        host.report(
          'Refused to apply an inline style attribute: the '
          'Content-Security-Policy does not allow it',
          isError: true,
        );
      }
      return decided[text] = allowed;
    };
  }

  /// Asks [policy] whether the page's script may compile strings; `null`
  /// when it is not asked.
  String? Function()? _evalJudge() {
    final judge = policy;
    if (judge == null || !isRemoteDocument) return null;
    final page = Uri.tryParse(_entryPath);
    if (page == null) return null;
    return () {
      _violationTarget = 0;
      return judge.evalRefusal(page);
    };
  }

  Uri? _observedPage;

  /// The element the policy is judging, or 0 for the document, which a
  /// violation it raises is fired at.
  var _violationTarget = 0;

  /// Violations that happened before the page's script could hear of them,
  /// by the element they are fired at.
  final List<(int, Map<String, Object?>)> _pendingViolations = [];

  void _stopObserving() {
    final page = _observedPage;
    if (page == null) return;
    policy?.observeViolations(page, null);
    _observedPage = null;
  }

  /// A violation of the page's policy, which script hears as a
  /// `securitypolicyviolation` event. Refused code (`inline`, `eval`) is
  /// fired at the element the session was judging and found in the page's
  /// own file; a refused file is fired at the document.
  PolicyViolation _observeViolation(PolicyViolation violation) {
    final isCode =
        violation.blockedUri == 'inline' || violation.blockedUri == 'eval';
    final placed = violation.placed(
      documentUri: switch (violation.documentUri.isEmpty) {
        true => _entryPath,
        false => null,
      },
      sourceFile: switch (isCode) {
        true => _entryPath,
        false => null,
      },
    );
    final target = switch (isCode) {
      true => _violationTarget,
      false => 0,
    };
    final fields = placed.eventFields;
    switch (_runtime) {
      case final ScriptRuntime runtime:
        runtime.firePolicyViolation(target, fields);
      case null:
        _pendingViolations.add((target, fields));
    }
    return placed;
  }

  /// Tells the script that started late of the violations that came before.
  void _flushViolations(ScriptRuntime runtime) {
    for (final (target, fields) in _pendingViolations) {
      runtime.firePolicyViolation(target, fields);
    }
    _pendingViolations.clear();
  }

  /// Marks the `<style>` elements among [nodes] the policy refuses.
  void _refuseStyles(FluffyDocument document, Iterable<int> nodes) {
    final judge = policy;
    if (judge == null || !isRemoteDocument) return;
    final page = Uri.tryParse(_entryPath);
    if (page == null) return;
    final arena = document.arena;
    final nonce = arena.atoms.intern('nonce');
    for (final node in nodes) {
      if (arena.tagAtom[node] != Atoms.style) continue;
      _violationTarget = node;
      final allowed = judge.allowsInlineStyle(
        page,
        arena.textContent(node),
        nonce: arena.attribute(node, nonce),
      );
      if (!allowed) document.refusedStyles.add(node);
    }
  }

  void _linkHovered(String href) {
    if (isRemoteDocument) _loader.linkHovered(href);
  }

  /// The icon the page names, resolved against its address. A touch icon
  /// is used only when there is no plain one.
  String? _iconOf(FluffyDocument document, String baseUrl) {
    final atoms = document.arena.atoms;
    final link = atoms.lookup('link');
    final rel = atoms.lookup('rel');
    final href = atoms.lookup('href');
    if (link < 0 || rel < 0 || href < 0) return null;
    String? touch;
    for (final node in document.arena.descendants(document.parsed?.root ?? 0)) {
      if (document.arena.tagAtom[node] != link) continue;
      final tokens = (document.arena.attribute(node, rel) ?? '')
          .toLowerCase()
          .split(RegExp(r'\s+'));
      final target = document.arena.attribute(node, href)?.trim() ?? '';
      if (target.isEmpty) continue;
      if (tokens.contains('icon')) return _remoteUrl(target, baseUrl);
      if (tokens.contains('apple-touch-icon')) {
        touch ??= _remoteUrl(target, baseUrl);
      }
    }
    return touch;
  }

  String _fallbackTitle() {
    if (!isRemoteDocument) return p.basename(_entryPath);
    return Uri.tryParse(_entryPath)?.host ?? _entryPath;
  }

  static final RegExp _baseTag = RegExp(
    r'''<base\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );

  /// The language the root element of [html] names, which picks the fonts
  /// Chrome falls back to for the page's text.
  String? _documentLang(String html) {
    final head = html.substring(0, html.length.clamp(0, _langWindow));
    final tagStart = head.toLowerCase().indexOf(_htmlTagStart);
    if (tagStart < 0) return null;
    final tagEnd = html.indexOf('>', tagStart);
    if (tagEnd < 0) return null;
    final match = _langAttribute.firstMatch(html.substring(tagStart, tagEnd));
    if (match == null) return null;
    return match.group(1) ?? match.group(2) ?? match.group(3);
  }

  static const String _htmlTagStart = '<html';

  /// How far into a page its root element is looked for.
  static const int _langWindow = 8192;
  static final RegExp _langAttribute = RegExp(
    r'''\slang\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))''',
    caseSensitive: false,
  );

  /// The address relative references resolve against. A web page may move it
  /// with `<base href>`, which has to be known before anything loads.
  String _documentBase(String html) {
    if (!isRemoteDocument) return _entryPath;
    final match = _baseTag.firstMatch(headOf(html));
    if (match == null) return _entryPath;
    final href = match.group(1) ?? match.group(2) ?? match.group(3) ?? '';
    final page = Uri.tryParse(_entryPath);
    final moved = Uri.tryParse(href.trim());
    if (page == null || moved == null || href.trim().isEmpty) {
      return _entryPath;
    }
    return page.resolveUri(moved).removeFragment().toString();
  }

  String? _titleOf(FluffyDocument document) {
    for (final node in document.arena.descendants(document.parsed?.root ?? 0)) {
      if (document.arena.tagAtom[node] == Atoms.title) {
        final text = document.arena.textContent(node).trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  /// The web address [reference] stands for, or `null` for a local file.
  /// Relative references resolve against [from], or the page's base address.
  String? _remoteUrl(
    String reference,
    String? from, {
    bool keepFragment = false,
  }) {
    final trimmed = reference.trim();
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return trimmed;
    }
    final base = from ?? _baseUrl;
    final baseUri = switch (_isWebAddress(base)) {
      true => Uri.tryParse(base),
      false => null,
    };
    if (lower.startsWith('//')) {
      return '${baseUri?.scheme ?? 'https'}:$trimmed';
    }
    if (baseUri == null || trimmed.isEmpty || trimmed.startsWith('#')) {
      return null;
    }
    final target = Uri.tryParse(trimmed);
    if (target == null || target.hasScheme) return null;
    final resolved = baseUri.resolveUri(target);
    return switch (keepFragment) {
      true => resolved.toString(),
      false => resolved.removeFragment().toString(),
    };
  }

  String? _remoteText(String url, String destination) {
    final remote = _remote;
    if (remote == null) return null;
    final text = remote.textIfDone(url);
    if (text == null) remote.request(url, destination: destination);
    return text;
  }

  String? _readText(
    String reference, {
    String? from,
    String destination = 'empty',
  }) {
    if (reference.startsWith('blob:')) {
      final blob = _runtime?.network.data.blobUrls[reference];
      if (blob == null) return null;
      return utf8.decode(blob.bytes, allowMalformed: true);
    }
    final remoteUrl = _remoteUrl(reference, from);
    if (remoteUrl != null) return _remoteText(remoteUrl, destination);
    if (isRemoteDocument || !resolver.isLocal(reference)) return null;
    final path = resolver.resolve(reference, from: from);
    dependencies.add(path);
    return sources.readText(path);
  }

  /// Script fetches the host has not answered yet.
  var _fetchesInFlight = 0;

  /// Whether nothing the page asked for is still on its way: no file, no
  /// script fetch, no sheet change waiting to apply. Timers are the
  /// runtime's to report.
  bool get isNetworkIdle {
    final remote = _remote;
    final filesPending =
        remote != null && remote.requestedCount != remote.arrivedCount;
    return !filesPending &&
        _fetchesInFlight == 0 &&
        !_stylesDirty &&
        !_pageFonts.hasPending;
  }

  /// Whether a web font the page uses is still on its way.
  bool get isLoadingFonts => _pageFonts.hasPending;

  /// Whether every file the page asked for is in and no sheet change waits:
  /// what a page needs to be frozen whole. Script fetches may still be on
  /// their way; a frozen page hears their answers when it is shown again.
  bool get _filesIdle {
    final remote = _remote;
    final filesPending =
        remote != null && remote.requestedCount != remote.arrivedCount;
    return !filesPending && !_stylesDirty;
  }

  /// Fires the window's `load` once the pictures the page holds have
  /// arrived or failed, as a browser does, or after [_loadWaitCap] at most;
  /// the network counts as busy meanwhile. With no picture to wait for it
  /// fires at once, in the task that ran the page's last script.
  void _loadAfterPictures(
    ScriptRuntime runtime,
    PreviewImages images,
    void Function() fire,
  ) {
    final pictures = images.whenPicturesSettled();
    if (pictures == null) {
      fire();
      return;
    }
    _fetchesInFlight++;
    var fired = false;
    void once() {
      if (fired) return;
      fired = true;
      _fetchesInFlight--;
      if (!_created || _runtime != runtime) return;
      fire();
    }

    unawaited(
      pictures
          .timeout(_loadWaitCap)
          .then(
            (_) => once(),
            onError: (Object _) => once(),
          ),
    );
  }

  static const Duration _loadWaitCap = Duration(seconds: 10);

  Future<FetchResponse> _fetch(
    String url,
    String method,
    String? body,
    Map<String, String> headers,
  ) async {
    _fetchesInFlight++;
    try {
      return await _answerFetch(url, method, body, headers);
    } finally {
      _fetchesInFlight--;
    }
  }

  Future<FetchResponse> _answerFetch(
    String url,
    String method,
    String? body,
    Map<String, String> headers,
  ) async {
    final uri = Uri.tryParse(url);
    final remoteUrl = _remoteUrl(url, null);
    if (remoteUrl != null) {
      final remote = _remote;
      final target = Uri.tryParse(remoteUrl);
      if (remote == null || target == null) {
        throw const FormatException(
          'Network requests are not available in the preview',
        );
      }
      final response = await remote.fetcher.fetch(
        target,
        method: method,
        body: body,
        headers: {
          // `Sec-` names belong to the browser; a script cannot set them.
          for (final entry in headers.entries)
            if (!entry.key.toLowerCase().startsWith('sec-'))
              entry.key: entry.value,
          'Sec-Fetch-Dest': 'empty',
          'Sec-Fetch-Mode': 'cors',
        },
      );
      if (response == null) {
        throw const FormatException('Network request failed');
      }
      return FetchResponse(
        status: response.status,
        statusText: response.statusText,
        headers: response.headers,
        body: utf8.decode(response.bytes, allowMalformed: true),
        bodyBytes: response.bytes,
        url: response.url,
      );
    }
    if (isRemoteDocument ||
        uri == null ||
        (uri.hasScheme && uri.scheme != 'file')) {
      throw const FormatException(
        'Network requests are not available in the preview',
      );
    }
    return _fetchLocal(url) ??
        FetchResponse(status: 404, statusText: 'Not Found', body: '', url: url);
  }

  /// A local file as a reply, or `null` when it does not exist.
  FetchResponse? _fetchLocal(String url) {
    final uri = Uri.tryParse(url);
    final isOtherScheme = uri != null && uri.hasScheme && uri.scheme != 'file';
    if (isRemoteDocument || uri == null || isOtherScheme) return null;
    final path = switch (uri.scheme == 'file') {
      true => uri.toFilePath(),
      false => resolver.resolve(url),
    };
    dependencies.add(path);
    final bytes = sources.readBytes(path);
    if (bytes == null) return null;
    return FetchResponse(
      status: 200,
      statusText: 'OK',
      body: utf8.decode(bytes, allowMalformed: true),
      bodyBytes: bytes,
      url: url,
    );
  }

  void _styleSheetsChanged() {
    if (_stylesDirty) return;
    _stylesDirty = true;
    scheduleMicrotask(_sheetChangesDue);
  }

  void _sheetChangesDue() {
    if (!_created) return;
    // A geometry or style read applied the change already, and the load
    // may have waited only for it.
    if (!_stylesDirty) {
      _checkSettled();
      return;
    }
    // A script task its slice stopped sees no sheet change under it: the
    // sheets are read again once it is done.
    if (_runtime case final runtime? when runtime.isBusy) {
      runtime.whenIdle(_sheetChangesDue);
      return;
    }
    // On a host that styles in slices, a page still parsed here reads its
    // sheets ahead one per slice first: the pieces it took in may hold
    // sheets not parsed yet, which reading them all again would parse in
    // one block.
    if (styleSlice case final slice?
        when _parsingInPlace && !_sheetsReadAhead) {
      _readSheetsAhead(slice);
      return;
    }
    _sheetsReadAhead = false;
    _applySheetChanges();
    _document.notifyChanged();
    // The load may have waited only for this.
    _checkSettled();
  }

  /// Whether the sheets of the page on screen were read ahead for the
  /// sheet change due, and whether that reading is under way.
  var _sheetsReadAhead = false;
  var _readingAhead = false;

  /// Parses the sheets of the page on screen into the sheet cache, as many
  /// as [slice] lets per task, then applies the sheet change due.
  void _readSheetsAhead(Duration slice) {
    if (_readingAhead) return;
    _readingAhead = true;
    final document = _document;
    final nodes = List.of(document.sheetNodes);
    var next = 0;
    void step() {
      if (!_created || !identical(document, _document)) {
        _readingAhead = false;
        return;
      }
      final clock = Stopwatch()..start();
      var worked = false;
      while (next < nodes.length && !(worked && clock.elapsed >= slice)) {
        document.prepareSheet(nodes[next++]);
        worked = true;
      }
      if (next < nodes.length) {
        Timer.run(step);
        return;
      }
      _readingAhead = false;
      _sheetsReadAhead = true;
      _sheetChangesDue();
    }

    step();
  }

  /// Applies sheet changes a script made and has not seen applied yet, so a
  /// geometry or style read right after them sees them. Cheap when none
  /// wait.
  void _flushSheetChanges() {
    if (!_stylesDirty || !_created) return;
    _applySheetChanges();
    _document.notifyChanged();
  }

  /// Re-reads every stylesheet after a script changed one.
  void _applySheetChanges() {
    _stylesDirty = false;
    final scripts = _runtime;
    if (scripts != null) {
      scripts.flushStyleSheets();
      _document.extraSheets
        ..clear()
        ..addAll(scripts.adoptedStyleText());
      _document.extraScopedSheets
        ..clear()
        ..addAll(scripts.adoptedScopedText());
    }
    // A page still parsed here on a host that styles in slices is styled
    // by the parse, a slice at a time, before the scripts below run.
    final sliced = styleSlice != null && _parsingInPlace;
    _document.reloadStyles(later: sliced);
    _queueFontFaces(_document.fontFaces);
  }

  void _titleChanged(String value) {
    if (_freezing) return;
    title = value;
    _shownTitle = value;
    host.titleChanged(value);
    notifyListeners();
  }

  void _imageRedecoded() {
    if (!_created) return;
    _document.notifyChanged();
  }

  /// A picture, or a font, changed what the page looks like: every box that
  /// measured it must measure again.
  void _imageLoaded([PreviewImages? images]) {
    final isStaged = images != null && !identical(images, _images);
    if (!_created || isStaged) return;
    _document.layout.store.invalidateAll();
    _document.arena.markDirty(
      _document.layout.rootElement(),
      DirtyFlags.layout | DirtyFlags.paint,
    );
    _document.notifyChanged();
  }

  /// `@font-face` rules whose family no element has used yet. A font is
  /// fetched only once something is styled with it, as in a browser, so a
  /// page that declares twenty weights pays for the two it shows.
  List<FontFaceRule> _waitingFaces = [];
  final Set<int> _familyListsSeen = {};
  final Set<String> _familiesUsed = {};
  var _stylesSeen = 0;

  /// Takes the page's `@font-face` rules. A [newPage] drops what the page
  /// before was loading; sheets that arrive later add to the same page.
  void _queueFontFaces(List<FontFaceRule> faces, {bool newPage = false}) {
    if (newPage) _pageFonts.beginPage();
    _waitingFaces = [...faces];
    _familyListsSeen.clear();
    _familiesUsed.clear();
    _stylesSeen = 0;
    _loadUsedFonts();
  }

  /// Starts the fonts of the waiting faces that some computed style names.
  void _loadUsedFonts() {
    if (_waitingFaces.isEmpty || !_created) return;
    final engine = _document.styles;
    final atoms = _document.arena.atoms;
    final pool = engine.pool;
    for (var id = _stylesSeen; id < pool.length; id++) {
      final atom = pool[id].fontFamilyAtom;
      if (atom < 0 || !_familyListsSeen.add(atom)) continue;
      for (final raw in atoms.resolve(atom).split(',')) {
        final name = raw.trim().replaceAll('"', '').replaceAll("'", '');
        if (name.isNotEmpty) _familiesUsed.add(name.toLowerCase());
      }
    }
    _stylesSeen = pool.length;
    final due = [
      for (final face in _waitingFaces)
        if (_familiesUsed.contains(face.family.toLowerCase())) face,
    ];
    if (due.isEmpty) return;
    _waitingFaces.removeWhere(due.contains);
    _pageFonts.start(due);
  }

  late final PageFonts _pageFonts = PageFonts(
    resolver: _fonts,
    clock: _fontClock,
    namespace: () => 'fx${_entryPath.hashCode.toRadixString(16)}_',
    addressOf: _fontAddress,
    fetch: _fontBytes,
    changed: _imageLoaded,
    onScratchFreed: () => onScratchFreed?.call(),
  );

  /// Where the font file [reference] names is: a `data:` URL as it is, a web
  /// address, or the path of a file the page may read.
  String? _fontAddress(String reference) {
    if (reference.startsWith('data:')) return reference;
    final remoteUrl = _remoteUrl(reference, null);
    if (remoteUrl != null) return remoteUrl;
    if (isRemoteDocument || !resolver.isLocal(reference)) return null;
    return resolver.resolve(reference);
  }

  Future<Uint8List?> _fontBytes(String address) async {
    if (address.startsWith('data:')) return decodeDataUri(address);
    final isRemoteAddress =
        address.startsWith('http://') || address.startsWith('https://');
    if (isRemoteAddress) return _remote?.fetch(address, destination: 'font');
    await _fontLatency?.call(address);
    dependencies.add(address);
    return sources.readBytes(address);
  }

  /// Offers the page on screen to the loader, which may keep it for back
  /// and forward, as a page of [nextKey] replaces it; disposes it otherwise.
  void _leaveCurrent(Object? nextKey, {required bool idle}) {
    if (_current != null && _loader.keepLeavingPage(nextKey, idle: idle)) {
      return;
    }
    _disposeCurrent();
  }

  /// Takes the page on screen away whole, its scripts frozen.
  DetachedPage? _detachShown() {
    final current = _current;
    final images = _images;
    if (!_created || current == null || images == null) return null;
    final runtime = _runtime;
    _freezing = true;
    try {
      runtime?.freeze();
    } finally {
      _freezing = false;
    }
    current.releaseCaches();
    final page = DetachedPage(
      key: pageKey,
      entryPath: _shownEntryPath,
      baseUrl: _baseUrl,
      title: _shownTitle,
      faviconUrl: _shownFavicon,
      scrollY: controller.scrollY,
      document: current,
      runtime: runtime,
      canvases: _canvases,
      images: images,
    );
    _current = null;
    _runtime = null;
    _canvases = null;
    _images = null;
    _interaction = null;
    _pendingFocus = DocumentArena.noNode;
    _created = false;
    return page;
  }

  /// Shows [page] again, as back and forward do, in place of the page on
  /// screen, which is offered to the loader or disposed. A load waiting to
  /// be shown is dropped. The page keeps its layout and scroll position;
  /// its scripts hear `pageshow` with `persisted` set.
  void _restore(DetachedPage page) {
    if (page.isDisposed) return;
    final idle = _isIdle;
    _abandonStaged();
    _leaveCurrent(page.key, idle: idle);
    _beginPage();
    _entryPath = page.entryPath;
    _shownEntryPath = page.entryPath;
    pageKey = page.key;
    _baseUrl = page.baseUrl;
    _current = page.document;
    page.document.isLeaving = false;
    _applyColorScheme(page.document);
    _runtime = page.runtime;
    _canvases = page.canvases;
    _images = page.images;
    _created = true;
    _loadBegun = false;
    _settledReported = true;
    title = page.title;
    _shownTitle = page.title;
    faviconUrl = page.faviconUrl;
    _shownFavicon = page.faviconUrl;
    highlightNode = -1;
    dependencies.clear();
    loadProgress.value = 1;
    find.refresh();
    _queueFontFaces(page.document.fontFaces, newPage: true);
    controller
      ..updateExtent(
        page.document.layout.documentHeight,
        controller.viewportHeight,
      )
      ..restoreScroll(page.scrollY);
    host.titleChanged(page.title);
    page.runtime?.thaw();
    if (!_pageVisible) page.runtime?.setVisible(visible: false);
    _backgroundTimers.poke();
    notifyListeners();
  }

  /// Shows or hides the page on screen, and the pages loaded after it, to
  /// their scripts through `document.visibilityState`, as for a tab in the
  /// background.
  ///
  /// While hidden, its `setTimeout` and `setInterval` run at the throttled
  /// rate of [BackgroundTimers] and its animation frames wait for it to be
  /// shown.
  void setPageVisible({required bool visible}) {
    _pageVisible = visible;
    _runtime?.setVisible(visible: visible);
    switch (visible) {
      case true:
        _backgroundTimers.show();
      case false:
        _backgroundTimers.hide();
    }
  }

  late final BackgroundTimers _backgroundTimers = BackgroundTimers(
    wake: (hiddenFor) => _runtime?.backgroundTick(hiddenFor),
    hasWork: () => _runtime?.hasBackgroundWork ?? false,
  );

  var _pageVisible = true;

  /// Whether the pages of this session are shown, as [setPageVisible] said.
  bool get isPageVisible => _pageVisible;

  /// Whether the session is bringing a page in, or the page on screen has
  /// script that will run again: timers it set. A host that watches memory
  /// looks closer at a session that is.
  bool get isWorking =>
      _staged != null ||
      _arriving != null ||
      _loader.isLoading ||
      _parsingInPlace ||
      (_runtime?.hasBackgroundWork ?? false);

  /// Lets go of what the page on screen can build again, shaped text,
  /// layout and decoded pictures, for a tab in the background. The page
  /// lays out and decodes again when it is shown.
  void releaseCaches() {
    _current?.releaseCaches(layout: true);
    _images?.releaseDecoded();
    onScratchFreed?.call();
  }

  /// Drops the page on screen and any page waiting to be shown, leaving an
  /// empty one, for a tab the host discards to save memory. [reload] brings
  /// a page back.
  void discardPage() {
    _abandonStaged();
    _disposeCurrent();
    _beginPage();
    pageKey = null;
    _loadBegun = false;
    loadProgress.value = 1;
    onScratchFreed?.call();
    notifyListeners();
  }

  void _disposeCurrent() {
    if (_created) {
      _canvases?.dispose();
      _canvases = null;
      _runtime?.dispose();
      _runtime = null;
      _images?.dispose();
      _images = null;
      _interaction = null;
      _pendingFocus = DocumentArena.noNode;
    }
    _current?.dispose();
    _current = null;
    _created = false;
  }

  void _focusRequested(int node) {
    if (_interaction case final interaction?) {
      interaction.focusNode(node);
      return;
    }
    _pendingFocus = node;
  }

  /// Hooks the interaction controller the view created, for script requests.
  void attachInteraction(InteractionController interaction) {
    _interaction = interaction;
    final pending = _pendingFocus;
    _pendingFocus = DocumentArena.noNode;
    if (pending != DocumentArena.noNode) interaction.focusNode(pending);
    interaction
      ..onNavigate = _navigate
      ..onLink = ((href, target) => _navigate(
        href,
        target: target,
        referrerPolicy: _linkReferrerPolicy(interaction.followedLink),
      ))
      ..onBackgroundLink = ((href) => _navigate(
        href,
        background: true,
        referrerPolicy: _linkReferrerPolicy(interaction.followedLink),
      ))
      ..onLinkHover = _linkHovered
      ..onFormSubmit = _submitForm;
  }

  NavigationHost? get _navigator => switch (host) {
    final NavigationHost navigator => navigator,
    _ => null,
  };

  /// Follows [href]: a fragment scrolls, a web address goes to the host, a
  /// local file replaces the page. Other schemes such as `mailto:` are
  /// handed to the host as external.
  /// The referrer policy [link] asks for itself: `no-referrer` for
  /// `rel=noreferrer`, else its `referrerpolicy` attribute, else `null`.
  String? _linkReferrerPolicy(int link) =>
      referrerPolicyOf(_document.arena, link);

  void _navigate(
    String href, {
    String? target,
    bool background = false,
    String? referrerPolicy,
  }) {
    final reference = href.trim();
    if (reference.startsWith('#')) {
      _followFragment(reference.substring(1));
      return;
    }
    final scheme = Uri.tryParse(reference)?.scheme.toLowerCase() ?? '';
    if (scheme == 'javascript') return;
    final isOtherScheme =
        scheme.length > 1 &&
        scheme != 'http' &&
        scheme != 'https' &&
        scheme != 'file';
    if (isOtherScheme) {
      host.openExternal(reference);
      return;
    }
    final web = switch (_remoteUrl(reference, null, keepFragment: true)) {
      final String url => Uri.tryParse(url),
      null => null,
    };
    if (web != null) {
      _goToWebAddress(
        web,
        newTab: target == '_blank' || background,
        background: background,
        referrerPolicy: referrerPolicy,
      );
      return;
    }
    if (isRemoteDocument) return;
    final path = resolver.resolve(reference);
    final text = sources.readText(path);
    if (text == null) {
      host.report('Cannot open "$href": file not found.', isError: false);
      return;
    }
    reload(text, entryPath: path);
  }

  void _goToWebAddress(
    Uri uri, {
    bool newTab = false,
    bool background = false,
    NavigationBody? body,
    String? referrerPolicy,
  }) {
    final page = Uri.tryParse(_entryPath);
    final isSamePage =
        page != null &&
        body == null &&
        !newTab &&
        uri.hasFragment &&
        uri.removeFragment() == page.removeFragment();
    if (isSamePage) {
      _followFragment(uri.fragment);
      return;
    }
    switch (_navigator) {
      case final NavigationHost navigator:
        navigator.navigate(
          uri,
          newTab: newTab,
          background: background,
          body: body,
          referrerPolicy: referrerPolicy,
        );
      case null:
        host.openExternal(uri.toString());
    }
  }

  static String _decodedFragment(String fragment) {
    try {
      return Uri.decodeComponent(fragment);
    } on ArgumentError {
      return fragment;
    }
  }

  /// Scrolls to the element with id [fragment] (percent-encoded as in an
  /// address), or to the top when it is empty, without telling the host.
  void scrollToFragment(String fragment) =>
      _scrollToFragment(_decodedFragment(fragment));

  /// Scrolls to [fragment] and, in a page with an address, tells the host
  /// the address now ends with it.
  void _followFragment(String fragment) {
    _scrollToFragment(_decodedFragment(fragment), smooth: _rootScrollsSmoothly);
    final page = Uri.tryParse(_entryPath);
    if (page == null || !isRemoteDocument) return;
    _navigator?.fragmentNavigated(switch (fragment.isEmpty) {
      true => page.removeFragment(),
      false => page.replace(fragment: fragment),
    });
  }

  /// Sends a form the way the browser would: `GET` puts the fields in the
  /// query, `POST` carries them as the body.
  void _submitForm(int form, int submitter) {
    if (_navigator == null) return;
    final submission = FormSubmission.collect(
      _document.arena,
      form,
      submitter: submitter,
    );
    final action = switch (submission.action.trim().isEmpty) {
      true => _entryPath,
      false => submission.action,
    };
    final destination = switch (_remoteUrl(action, null, keepFragment: true)) {
      final String url => Uri.tryParse(url),
      null => null,
    };
    if (destination == null) return;
    final newTab = submission.target == '_blank';
    final referrerPolicy = _linkReferrerPolicy(form);
    switch (submission.isPost) {
      case true:
        _goToWebAddress(
          destination.removeFragment(),
          newTab: newTab,
          body: NavigationBody(
            contentType: 'application/x-www-form-urlencoded',
            text: submission.urlEncoded,
          ),
          referrerPolicy: referrerPolicy,
        );
      case false:
        _goToWebAddress(
          destination.removeFragment().replace(query: submission.urlEncoded),
          newTab: newTab,
          referrerPolicy: referrerPolicy,
        );
    }
  }

  /// Whether the root element asks for smooth scrolls.
  bool get _rootScrollsSmoothly {
    if (!_created) return false;
    final root = _document.layout.rootElement();
    if (root == DocumentArena.noNode) return false;
    return _document.layout.style(root).keywordOf(Prop.scrollBehavior) ==
        Kw.smooth;
  }

  /// Scrolls the element with id [id] into view, if the page has one; a
  /// [smooth] scroll animates there.
  void _scrollToFragment(String id, {bool smooth = false}) {
    void scrollTo(double y) => switch (smooth) {
      true => controller.animateTo(y),
      false => controller.scrollTo(y),
    };
    if (id.isEmpty) {
      scrollTo(0);
      return;
    }
    final atom = _document.arena.atoms.lookup(id);
    if (atom < 0) return;
    final node = _document.arena.elementById(atom);
    if (node == DocumentArena.noNode) return;
    _document.layoutFor(node);
    controller.updateExtent(
      _document.layout.documentHeight,
      controller.viewportHeight,
    );
    scrollTo(_document.layout.borderBoxInDocument(node).top);
  }

  /// Highlights the element at the editor cursor [offset], if any.
  void highlightSourceOffset(int offset) {
    if (!_created) return;
    final node = sourceMap.elementAt(offset);
    if (node == highlightNode) return;
    highlightNode = node;
    notifyListeners();
  }

  /// Called when the inspector or Ctrl+click picked [node]: reports where it
  /// lives in the source.
  void inspectNode(int node) {
    highlightNode = node;
    final offset = sourceMap.startOf(node);
    if (offset >= 0) onJumpToSource?.call(offset);
    notifyListeners();
  }

  void setInspecting({required bool value}) {
    if (inspecting == value) return;
    inspecting = value;
    if (!value) highlightNode = -1;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pageFonts.dispose();
    if (_fonts.onChange == _fontsChanged) {
      _fonts
        ..onChange = null
        ..dispose();
    }
    controller.removeListener(_viewMoved);
    _stopObserving();
    _backgroundTimers.show();
    _reloadGeneration++;
    _abandonStaged();
    _loader.dispose();
    _remote?.dispose();
    _disposeCurrent();
    find.dispose();
    loadProgress.dispose();
    controller.dispose();
    super.dispose();
  }
}

/// What the session lets its loader do.
final class _SessionLoading implements LoaderSession {
  _SessionLoading(this.session);

  final PreviewSession session;

  @override
  String get entryPath => session._entryPath;

  @override
  bool get isRemoteDocument => session.isRemoteDocument;

  @override
  String get baseUrl => session._baseUrl;

  @override
  Object? get pageKey => session.pageKey;

  @override
  FluffyDocument? get shownDocument => switch (session._created) {
    true => session._current,
    false => null,
  };

  @override
  ScriptRuntime? get shownRuntime => session._runtime;

  @override
  RemoteResources? get remote => session._remote;

  @override
  ({int requested, int arrived}) get files => switch (session._remote) {
    final RemoteResources remote => (
      requested: remote.requestedCount,
      arrived: remote.arrivedCount,
    ),
    null => (requested: 0, arrived: 0),
  };

  @override
  String? remoteUrl(String reference, String? from) =>
      session._remoteUrl(reference, from);

  @override
  String? requestFile(
    String reference,
    String baseUrl, {
    required String destination,
  }) => session._requestFile(reference, baseUrl, destination: destination);

  @override
  LoadTicket beginLoad({
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) => session._beginLoad(
    entryPath: entryPath,
    resetScroll: resetScroll,
    scroll: scroll,
    pageKey: pageKey,
  );

  @override
  bool isCurrent(LoadTicket ticket) => session._isCurrent(ticket);

  @override
  void loadBytes(Uint8List bytes, HtmlDecoder decode, LoadTicket ticket) =>
      session._loadBytes(bytes, decode, ticket);

  @override
  StagedPage stage(String text, LoadTicket ticket, {required StageFill fill}) =>
      session._stage(text, ticket, fill: fill);

  @override
  void show(StagedPage page) => session._show(page);

  @override
  void reconsider(StagedPage page) => session._reconsider(page);

  @override
  bool isShown(FluffyDocument document) =>
      session._created && identical(session._current, document);

  @override
  void grew(
    FluffyDocument document, {
    required int first,
    required List<int> scripts,
    required List<int> sheets,
  }) {
    // What arrives after the first cascade waits to be styled until
    // something reads it, as the rest of a page loaded whole does.
    document.styles.parsedFrom(first);
    // The sheets above a script the parser stopped at apply before it runs.
    session
      .._sheetsParsed(document, sheets)
      .._parsedMore(first, scripts);
    document.notifyChanged();
  }

  @override
  bool retitle(FluffyDocument document) => session._retitle(document);

  @override
  void parsingDone({required bool declarativeShadow}) =>
      session._parsingDone(declarativeShadow: declarativeShadow);

  @override
  DetachedPage? detachShown() => session._detachShown();

  @override
  void restore(DetachedPage page) => session._restore(page);
}

final class _SessionEnvironment implements DomEnvironment {
  _SessionEnvironment(this.session);

  final PreviewSession session;

  FluffyDocument get _document => session.document;

  @override
  double get viewportWidth => _document.layout.viewportWidth;

  @override
  double get viewportHeight => _document.layout.viewportHeight;

  @override
  double get scrollY => session.controller.scrollY;

  @override
  double get scrollX => _document.layout.scrolledAcross;

  @override
  ({double offset, double client})? widths(int node) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length || !arena.isElement(node)) {
      return null;
    }
    session._flushSheetChanges();
    if (!_document.layoutWidthFor(node)) return null;
    final offset = _document.layout.width(node);
    final metrics = BoxMetrics(
      _document.layout.style(node),
      offset,
      _document.layout.units,
    );
    final client = switch (_editorBox(node, offset)) {
      final editor? => editor.width,
      null => offset - metrics.borderLeft - metrics.borderRight,
    };
    return (offset: offset, client: math.max(0.0, client));
  }

  @override
  ({double left, double top})? offsetPosition(int node) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length || !arena.isElement(node)) {
      return null;
    }
    session._flushSheetChanges();
    _document.commitAnimations();
    if (!_document.layoutOffsetFor(node)) return null;
    // Read off what the pass laid out: a geometry read would lay out more.
    final box = ClientRects(
      _document.layout,
      scrollY: scrollY,
    ).offsetBox(node);
    if (box == null) return null;
    return (left: box.left, top: box.top);
  }

  @override
  bool makesBox(int node) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length || !arena.isElement(node)) {
      return false;
    }
    return UsedStyle(_document.layout).makesBox(node);
  }

  @override
  double? usedLength(int node, int prop) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length || !arena.isElement(node)) {
      return null;
    }
    session._flushSheetChanges();
    _document.layoutFor(node);
    final used = UsedStyle(_document.layout);
    // A vertical offset resolves against the height of the box it is placed
    // in, which only its own layout settles.
    final isVertical = prop == Prop.top || prop == Prop.bottom;
    final container = used.containerOf(node);
    if (isVertical && container != DocumentArena.noNode) {
      _document.layoutFor(container);
    }
    return used.length(node, prop);
  }

  @override
  ({DomTracks columns, DomTracks rows})? gridTracks(int node) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length || !arena.isElement(node)) {
      return null;
    }
    session._flushSheetChanges();
    _document.layoutFor(node);
    final tracks = _document.layout.store.gridTracks[node];
    if (tracks == null) return null;
    return (
      columns: (sizes: tracks.columns, names: tracks.columnNames),
      rows: (sizes: tracks.rows, names: tracks.rowNames),
    );
  }

  @override
  bool get layoutOwed =>
      session._viewMoving() &&
      _document.restyleSlice != null &&
      _document.arena.pipelineDirtyMask &
              (DirtyFlags.style | DirtyFlags.layout) !=
          0;

  @override
  void ensureLayout() {
    session._flushSheetChanges();
    // Running transform and opacity animations update only what is painted;
    // script reads their computed values.
    _document.commitAnimations();
    _document.pump(
      viewportWidth,
      viewportHeight,
      visibleBottom: scrollY + viewportHeight,
    );
  }

  @override
  void ensureStyleFor(int node) {
    session._flushSheetChanges();
    _document
      ..commitAnimations()
      ..styleFor(node);
  }

  @override
  void ensureLayoutFor(int node) {
    session._flushSheetChanges();
    _document.commitAnimations();
    final arena = _document.arena;
    final layout = _document.layout;
    final sameView =
        layout.viewportWidth == viewportWidth &&
        layout.viewportHeight == viewportHeight;
    final isElement = node >= 0 && node < arena.length && arena.isElement(node);
    // A page not laid out for this view yet is laid out whole first.
    if (!sameView || !isElement) ensureLayout();
    if (isElement) _document.layoutFor(node);
  }

  @override
  ({double x, double y, double width, double height})? boundingBox(int node) {
    if (node < 0 ||
        node >= _document.arena.length ||
        !_document.arena.isElement(node)) {
      return null;
    }
    session._flushSheetChanges();
    _document.layoutFor(node);
    // An inline box is the bounds of its lines.
    final lines = ClientRects(
      _document.layout,
      scrollY: scrollY,
    ).untransformed(node);
    final rect = switch (lines.isEmpty) {
      true => _document.layout.borderBoxInDocument(node),
      false => lines.reduce((all, line) => all.expandToInclude(line)),
    };
    return _box(rect);
  }

  @override
  ({List<DomScrollStep> steps, DomBox? box}) scrollIntoViewSteps(
    int node, {
    required String block,
    required String inline,
  }) {
    final box = boundingBox(node);
    if (box == null) return (steps: const [], box: null);
    final engine = _document.layout;
    if (!UsedStyle(engine).makesBox(node)) return (steps: const [], box: box);
    final plan = ScrollIntoView(engine).plan(
      node,
      ui.Rect.fromLTWH(box.x, box.y, box.width, box.height),
      block: ScrollAlign.parse(block, ScrollAlign.start),
      inline: ScrollAlign.parse(inline, ScrollAlign.nearest),
    );
    return (
      steps: [
        for (final step in plan.steps)
          (node: step.node, left: step.scroll.dx, top: step.scroll.dy),
      ],
      box: _box(plan.box),
    );
  }

  /// Brings layout up to date down to [node] and returns its geometry, or
  /// `null` when [node] is not an element of the document.
  ClientRects? _geometryFor(int node) {
    final arena = _document.arena;
    if (node < 0 || node >= arena.length) return null;
    session._flushSheetChanges();
    _document.layoutFor(node);
    return ClientRects(_document.layout, scrollY: scrollY);
  }

  static DomBox _box(ui.Rect rect) =>
      (x: rect.left, y: rect.top, width: rect.width, height: rect.height);

  @override
  List<DomBox> clientRects(int node) {
    if (!_document.arena.isElement(node)) return const [];
    final geometry = _geometryFor(node);
    if (geometry == null) return const [];
    return [for (final rect in geometry.of(node)) _box(rect)];
  }

  @override
  DomBox? svgUserBox(int node) {
    if (!_document.arena.isElement(node)) return null;
    return switch (_geometryFor(node)?.svgUserBox(node)) {
      final rect? => _box(rect),
      null => null,
    };
  }

  @override
  List<DomBox> textRects(int node, int start, int end) {
    final geometry = _geometryFor(node);
    if (geometry == null) return const [];
    return [
      for (final rect in geometry.textRects(node, start, end)) _box(rect),
    ];
  }

  @override
  ({int parent, DomBox box})? offsetGeometry(int node) {
    if (!_document.arena.isElement(node)) return null;
    final geometry = _geometryFor(node);
    final box = geometry?.offsetBox(node);
    if (geometry == null || box == null) return null;
    return (parent: geometry.offsetParent(node), box: _box(box));
  }

  @override
  ({int width, int height, bool complete}) imageState(int node) =>
      switch (session._images) {
        final images? => images.stateOf(node),
        null => (width: 0, height: 0, complete: false),
      };

  @override
  DomBox clientBox(int node) {
    final geometry = _geometryFor(node);
    if (geometry == null) return (x: 0, y: 0, width: 0, height: 0);
    final client = _box(geometry.clientBox(node));
    return switch (_editorBox(node, _document.layout.width(node))) {
      final editor? => (
        x: editor.left,
        y: client.y,
        width: editor.width,
        height: client.height,
      ),
      null => client,
    };
  }

  @override
  ({double x, double y, double width, double height})? boxBelow(
    int node,
    double y,
  ) {
    if (node < 0 ||
        node >= _document.arena.length ||
        !_document.arena.isElement(node)) {
      return null;
    }
    // Browsers look at observed boxes after a frame's layout: before the
    // first frame, the reads of scripts lay out only what places their
    // boxes, so the view is laid out here as that frame lays it out, and
    // what is below it is estimated.
    final unpainted = _document.paintCount == 0;
    final viewBottom = scrollY + viewportHeight;
    if (unpainted && _document.needsLayoutFor(viewBottom)) ensureLayout();
    final rect = _document.estimatedBoxBelow(node, y);
    if (rect == null) return null;
    return (x: rect.left, y: rect.top, width: rect.width, height: rect.height);
  }

  @override
  void scrollTo(double y, {bool smooth = false}) {
    session._flushSheetChanges();
    // Layout may not have reached that far down the page yet.
    final height = _document.pump(
      viewportWidth,
      viewportHeight,
      visibleBottom: y + viewportHeight,
    );
    session.controller.updateExtent(height, session.controller.viewportHeight);
    switch (smooth) {
      case true:
        session.controller.animateTo(y);
      case false:
        session.controller.scrollTo(y);
    }
  }

  @override
  void scrollAcrossTo(double x) {
    session._flushSheetChanges();
    _document.scrollAcrossTo(x);
  }

  @override
  void requestUpdate() => _document.notifyChanged();

  static TimelineInset _insetOf(String inset) => TimelineInset.parse(
    inset
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(),
  );

  ResolvedTimeline _timelineOf({
    required int source,
    required int subject,
    required bool vertical,
    required String inset,
  }) {
    final timelines = _document.animations.timelines;
    if (subject >= 0) {
      return timelines.viewTimelineOf(
        subject,
        vertical: vertical,
        inset: _insetOf(inset),
      );
    }
    return timelines.scrollTimelineOf(switch (source) {
      DomTimelineSource.page => ScrollTimelines.viewport,
      _ => source,
    }, vertical: vertical);
  }

  @override
  DomTimeline? timelineState({
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  }) {
    ensureLayout();
    final timelines = _document.animations.timelines;
    final timeline = _timelineOf(
      source: source,
      subject: subject,
      vertical: vertical,
      inset: inset,
    );
    final geometry = timelines.geometry(timeline);
    if (geometry == null) return (progress: null, start: 0, end: 0);
    return (
      progress: ScrollTimelines.fraction(
        timeline,
        geometry,
        timelines.offset(timeline),
      ),
      start: geometry.coverStart,
      end: geometry.coverEnd,
    );
  }

  @override
  int timelineSource(int subject) {
    final source = _document.animations.timelines.nearestScroller(subject);
    return switch (source) {
      ScrollTimelines.viewport => DomTimelineSource.page,
      _ => source,
    };
  }

  @override
  List<DomScrollAnimation> scrollAnimations(int node) {
    ensureStyleFor(node);
    if (!_document.animations.hasScrollDriven) return const [];
    ensureLayout();
    return [
      for (final state in _document.animations.scrollDrivenOf(node))
        (
          name: state.name,
          index: state.index,
          timeline: switch (state.timeline) {
            final found? => (
              source: switch (found.source) {
                ScrollTimelines.viewport => DomTimelineSource.page,
                final element => element,
              },
              subject: found.subject,
              vertical: found.vertical,
            ),
            null => null,
          },
          progress: state.progress,
          rangeStart: state.rangeStart,
          rangeEnd: state.rangeEnd,
        ),
    ];
  }

  @override
  List<DomTimedAnimation> timedAnimations(int node) {
    ensureStyleFor(node);
    return _document.animations.timedOf(node);
  }

  @override
  List<int> timedAnimatedNodes() {
    ensureStyleFor(_document.layout.rootElement());
    return _document.animations.timedNodes;
  }

  @override
  String? timedEnded(int id) => _document.animations.endedAs(id);

  @override
  void controlTimedAnimation(
    int node,
    String key,
    String action, {
    double time = 0,
  }) {
    final chosen = TimedAction.values.where((each) => each.name == action);
    if (chosen.isEmpty) return;
    _document.animations.control(node, key, chosen.first, time: time);
    requestUpdate();
  }

  @override
  List<int> scrollAnimatedNodes() {
    if (!_document.animations.hasScrollDriven) return const [];
    ensureLayout();
    return [..._document.animations.scrollDrivenNodes]..sort();
  }

  @override
  void defineTimeline(
    String name, {
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  }) {
    _document.animations.timelines.scripted[name] = (
      source: switch (source) {
        DomTimelineSource.page => ScrollTimelines.viewport,
        _ => source,
      },
      subject: subject,
      vertical: vertical,
      inset: _insetOf(inset),
    );
  }

  @override
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  elementScroll(int node) {
    final engine = _document.layout;
    if (!_document.arena.isElement(node)) return null;
    session._flushSheetChanges();
    if (node == engine.rootElement()) return _rootScroll(engine);
    final arena = _document.arena;
    final isBody =
        arena.tagAtom[node] == Atoms.body &&
        arena.parentIdx[node] == engine.rootElement();
    // A form control scrolls its own text, whatever its overflow.
    if (_controlScroll(node) case final control?) return control;
    if (!engine.style(node).isScrollContainer && !isBody) return null;
    _document.layoutFor(node);
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(engine.style(node), box.width, engine.units);
    final clientWidth = box.width - metrics.borderLeft - metrics.borderRight;
    final clientHeight = box.height - metrics.borderTop - metrics.borderBottom;
    // A scroller's size reaches as far as it can scroll each way, which
    // for one reading from the right or turned starts left of or above 0.
    final range = switch (isBody) {
      true => _bodyRange(engine, node, metrics, clientWidth, clientHeight),
      false =>
        engine
            .scrollBounds(node, engine.style(node))
            .size
            .bottomRight(
              ui.Offset.zero,
            ),
    };
    final scroll = engine.scrollOf(node);
    return (
      left: scroll.dx,
      top: scroll.dy,
      width: clientWidth + range.dx,
      height: clientHeight + range.dy,
      clientWidth: clientWidth,
      clientHeight: clientHeight,
    );
  }

  @override
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  unscrolledOverflow(int node) {
    final engine = _document.layout;
    if (!_document.arena.isElement(node)) return null;
    session._flushSheetChanges();
    if (node == engine.rootElement()) return null;
    // An inline that is no box of its own, or an element shown through its
    // children, has no scroll size, whatever its lines cover.
    if (!UsedStyle(engine).makesBox(node)) {
      return (
        left: 0,
        top: 0,
        width: 0,
        height: 0,
        clientWidth: 0,
        clientHeight: 0,
      );
    }
    if (_controlScroll(node) case final control?) return control;
    final style = engine.style(node);
    if (style.isScrollContainer) return null;
    if (engine.measureReplaced(node, style) != null) return null;
    _document.layoutFor(node);
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, box.width, engine.units);
    final clientWidth = box.width - metrics.borderLeft - metrics.borderRight;
    final clientHeight = box.height - metrics.borderTop - metrics.borderBottom;
    final reach = engine.contentReach(node, style);
    return (
      left: 0,
      top: 0,
      width: clientWidth + reach.dx,
      height: clientHeight + reach.dy,
      clientWidth: clientWidth,
      clientHeight: clientHeight,
    );
  }

  /// The scroll size of the form control [node], or `null` for any other
  /// element: its client box when nothing reaches past it, as Chrome
  /// measures a control, not its border box. A single-line text field's
  /// client box is its inner editor, its content width, and it reaches as
  /// far as its value's text does; a textarea reaches as low as its lines
  /// and its padding.
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  _controlScroll(int node) {
    final engine = _document.layout;
    final arena = _document.arena;
    final tag = arena.tagAtom[node];
    final control =
        tag == Atoms.input || tag == Atoms.textarea || tag == Atoms.select;
    if (!control) return null;
    final style = engine.style(node);
    if (engine.measureReplaced(node, style) == null) return null;
    _document.layoutFor(node);
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, box.width, engine.units);
    final paddingWidth = box.width - metrics.borderLeft - metrics.borderRight;
    final paddingHeight = box.height - metrics.borderTop - metrics.borderBottom;
    final scroll = engine.scrollOf(node);
    final fields = FieldGeometry.of(engine);
    if (!fields.isTextField(node)) {
      // A list box reaches as low as its rows and its padding.
      final rows = switch (tag == Atoms.select &&
          engine.replaced.listBoxRows(arena, node) != null) {
        true =>
          metrics.paddingTop +
              ListBoxRows.of(arena, node).length *
                  engine.controls.listBoxRow(style) +
              metrics.paddingBottom,
        false => 0.0,
      };
      return (
        left: scroll.dx,
        top: scroll.dy,
        width: paddingWidth,
        height: math.max(paddingHeight, rows),
        clientWidth: paddingWidth,
        clientHeight: paddingHeight,
      );
    }
    // A text field's text scrolls inside it, where its painter shows it.
    final kept = fields.scrollOf(node);
    final contentWidth = math.max(
      0.0,
      paddingWidth - metrics.paddingLeft - metrics.paddingRight,
    );
    // A textarea that does not wrap reaches as far as its longest line.
    final unwrapped =
        tag == Atoms.textarea &&
        arena.attribute(node, arena.atoms.intern('wrap'))?.toLowerCase() ==
            'off';
    final paragraph = fields.paragraph(node, switch (unwrapped) {
      true => _unwrappedWidth,
      false => contentWidth,
    });
    if (fields.isMultiline(node)) {
      final lines =
          metrics.paddingTop + paragraph.height + metrics.paddingBottom;
      final across = switch (unwrapped) {
        true =>
          metrics.paddingLeft + paragraph.longestLine + metrics.paddingRight,
        false => 0.0,
      };
      return (
        left: kept.dx,
        top: kept.dy,
        width: math.max(paddingWidth, across),
        height: math.max(paddingHeight, lines),
        clientWidth: paddingWidth,
        clientHeight: paddingHeight,
      );
    }
    return (
      left: kept.dx,
      top: kept.dy,
      width: math.max(contentWidth, paragraph.longestLine),
      height: paddingHeight,
      clientWidth: contentWidth,
      clientHeight: paddingHeight,
    );
  }

  /// Wide enough that a textarea's lines never wrap.
  static const double _unwrappedWidth = 1e6;

  /// The left of the inner editor of the single-line text field [node] and
  /// its width, its client box as Chrome reads it, or `null` for any other
  /// element.
  ({double left, double width})? _editorBox(int node, double borderWidth) {
    final arena = _document.arena;
    if (arena.tagAtom[node] != Atoms.input) return null;
    final engine = _document.layout;
    final fields = FieldGeometry.of(engine);
    if (!fields.isTextField(node)) return null;
    final style = engine.style(node);
    if (engine.measureReplaced(node, style) == null) return null;
    final metrics = BoxMetrics(style, borderWidth, engine.units);
    return (
      left: metrics.borderLeft + metrics.paddingLeft,
      width: math.max(0.0, borderWidth - metrics.extraWidth),
    );
  }

  /// How far the content of the `body` [node] reaches past its padding box,
  /// without the boxes placed against a containing block outside it.
  ui.Offset _bodyRange(
    LayoutEngine engine,
    int node,
    BoxMetrics metrics,
    double clientWidth,
    double clientHeight,
  ) {
    final reach = ScrollReach(engine).of(node);
    return ui.Offset(
      math.max(0.0, reach.right - metrics.borderLeft - clientWidth),
      math.max(0.0, reach.bottom - metrics.borderTop - clientHeight),
    );
  }

  /// The scrollable overflow of the root: what the page scrolls over, which
  /// reaches past the root's own box when its content overflows it, as a body
  /// taller than a `height: 100%` html does. The page's own scroll position
  /// is [scrollX] and [scrollY]; the root element itself scrolls nowhere.
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })
  _rootScroll(LayoutEngine engine) {
    ensureLayout();
    final clientWidth = engine.viewportWidth;
    final clientHeight = engine.viewportHeight;
    return (
      left: 0,
      top: 0,
      width: math.max(clientWidth, engine.documentWidth),
      height: math.max(clientHeight, engine.documentHeight),
      clientWidth: clientWidth,
      clientHeight: clientHeight,
    );
  }

  /// The element boxes a smooth scroll is moving.
  final Map<int, ScrollAnimation> _elementScrolls = {};

  @override
  void scrollElementTo(
    int node, {
    double? left,
    double? top,
    bool smooth = false,
  }) {
    _elementScrolls.remove(node)?.cancel();
    // How far the box can scroll is known once it is laid out: a scroll a
    // script asks for before the first frame is kept, as in Chrome, not
    // clamped to nothing.
    ensureLayoutFor(node);
    final document = _document;
    if (_scrollField(node, left, top)) return;
    final from = document.layout.scrollOf(node);
    final toLeft = left ?? from.dx;
    final toTop = top ?? from.dy;
    if (!smooth) {
      _setElementScroll(document, node, toLeft, toTop);
      return;
    }
    final animation = ScrollAnimation(
      onStep: (fraction) {
        final replaced = !identical(document, session.document);
        if (replaced || fraction >= 1) _elementScrolls.remove(node)?.cancel();
        if (replaced) return;
        _setElementScroll(
          document,
          node,
          from.dx + (toLeft - from.dx) * fraction,
          from.dy + (toTop - from.dy) * fraction,
        );
      },
    );
    _elementScrolls[node] = animation;
    animation.start();
  }

  /// Scrolls the text of the text field or textarea [node] to [left] and
  /// [top], each kept when `null`, as far as its text reaches past its
  /// client box: a single-line field across, a textarea down, its lines
  /// wrapped. Whether [node] is such a field; a smooth scroll jumps.
  bool _scrollField(int node, double? left, double? top) {
    final engine = _document.layout;
    final fields = FieldGeometry.of(engine);
    if (!fields.isTextField(node)) return false;
    final control = _controlScroll(node);
    if (control == null) return false;
    final multiline = fields.isMultiline(node);
    // As far as scrollWidth and scrollHeight, whole pixels, reach past the
    // client box.
    final across = math.max(
      0.0,
      control.width.roundToDouble() - control.clientWidth.roundToDouble(),
    );
    final down = math.max(
      0.0,
      control.height.roundToDouble() - control.clientHeight.roundToDouble(),
    );
    final next = ui.Offset(
      switch (multiline) {
        true => 0,
        false => (left ?? control.left).clamp(0.0, across),
      },
      switch (multiline) {
        true => (top ?? control.top).clamp(0.0, down),
        false => 0,
      },
    );
    if (fields.scrollTo(node, next)) _document.notifyChanged();
    return true;
  }

  static void _setElementScroll(
    FluffyDocument document,
    int node,
    double left,
    double top,
  ) {
    final moved = document.layout.setScroll(node, left, top);
    if (moved) document.notifyChanged();
  }

  @override
  void alert(String message) => session.host.alert(message);

  @override
  bool confirm(String message) => session.host.confirm(message);

  @override
  String? prompt(String message, String defaultValue) =>
      session.host.prompt(message, defaultValue);

  @override
  bool get supportsFullscreen => session.onFullscreen != null;

  @override
  Future<bool> setFullscreen({required bool on}) async {
    final host = session.onFullscreen;
    if (host == null) return false;
    return host(on);
  }

  @override
  void navigate(String url, {bool newTab = false, bool noReferrer = false}) =>
      session._navigate(
        url,
        target: switch (newTab) {
          true => '_blank',
          false => null,
        },
        referrerPolicy: switch (noReferrer) {
          true => 'no-referrer',
          false => null,
        },
      );
}

/// The session's cookie jar as a page's `document.cookie` reaches it.
final class _SessionCookies implements HostCookies {
  _SessionCookies(this.session);

  final PreviewSession session;

  @override
  String? read() => session._readCookies();

  @override
  bool write(String cookie) => session._writeCookie(cookie);
}
