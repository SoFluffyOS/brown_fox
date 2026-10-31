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
import 'package:lumide_html_preview/src/session/background_timers.dart';
import 'package:lumide_html_preview/src/session/cookie_access.dart';
import 'package:lumide_html_preview/src/session/frozen_page.dart';
import 'package:lumide_html_preview/src/session/host_socket.dart';
import 'package:lumide_html_preview/src/session/input_handlers.dart';
import 'package:lumide_html_preview/src/session/load_trace.dart';
import 'package:lumide_html_preview/src/session/navigation_host.dart';
import 'package:lumide_html_preview/src/session/page_find.dart';
import 'package:lumide_html_preview/src/session/page_policy.dart';
import 'package:lumide_html_preview/src/session/platform_clipboard_access.dart';
import 'package:lumide_html_preview/src/session/preview_host.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';
import 'package:lumide_html_preview/src/session/preview_sources.dart';
import 'package:lumide_html_preview/src/session/remote_fetcher.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';
import 'package:lumide_html_preview/src/session/resource_hints.dart';
import 'package:lumide_html_preview/src/session/resource_scanner.dart';
import 'package:lumide_html_preview/src/session/session_memory.dart';
import 'package:lumide_html_preview/src/session/shared_images.dart';
import 'package:lumide_html_preview/src/session/staged_page.dart';
import 'package:lumide_html_preview/src/session/streamed_load.dart';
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
    this.hints,
    this.policy,
    this.blockingTimeout = const Duration(seconds: 8),
    SharedImages? sharedImages,
    this.parseWorker,
    this.compileWorker,
    this.scriptSlice,
    this.taskSlice,
    this.styleSlice,
    this.openWebSocket,
    FontClock? fontClock,
    Future<void> Function(String path)? fontLatency,
  }) : _entryPath = entryPath,
       _fontClock = fontClock ?? WallFontClock(),
       _fontLatency = fontLatency,
       _sharedImages = sharedImages,
       _fonts = fonts ?? FontResolver(),
       _storage = localStorage ?? {},
       controller = HtmlViewportController() {
    find = PageFind(document: () => document, controller: controller);
    controller.addListener(_viewMoved);
    if (remote != null) {
      _remote = RemoteResources(fetcher: remote, onArrived: _resourceArrived);
    }
    if (platformFonts != null) unawaited(_usePlatformFonts(platformFonts));
  }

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

  /// Where `<link rel="preconnect">` and the like, and links the pointer is
  /// over, are reported; web pages only.
  final ResourceHints? hints;

  /// The Content-Security-Policy and Referrer-Policy of web pages: told the
  /// `<meta>` policies, asked before inline script runs. Without it every
  /// inline script and style applies.
  final PagePolicy? policy;

  /// How long the first paint waits for stylesheets and scripts in `<head>`
  /// before showing the page without them.
  final Duration blockingTimeout;

  /// Where a page is decoded and parsed when it is still arriving, or larger
  /// than [wholeInPlaceBytes], so this isolate stays free for input
  /// meanwhile; without it every page is parsed here. The host owns and
  /// closes it.
  final HtmlParseWorker? parseWorker;

  /// Where script files of [ScriptCompileWorker.minimumLength] bytes or
  /// more are decoded, parsed and compiled as they arrive, so this isolate
  /// only runs them; without it every script compiles here. The host owns
  /// and closes it.
  final ScriptCompileWorker? compileWorker;

  /// Opens a script's `WebSocket` to [url] offering [protocols], as the
  /// host's network does it, through its proxy and with its cookies; unset,
  /// the socket connects over `dart:io` directly.
  final Future<WebSocket> Function(Uri url, List<String> protocols)?
  openWebSocket;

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

  /// Bumped by every reload, so a parse that comes back from the worker
  /// after a newer reload, or after [dispose], is dropped.
  var _reloadGeneration = 0;

  /// The page whose body is still downloading and being parsed, staged or
  /// on screen.
  StreamedLoad? _loading;

  /// How long a body that is still small may take before it is parsed as
  /// it arrives anyway, so a slow page shows its top early.
  static const Duration streamAfter = Duration(milliseconds: 16);

  /// A body that is all here and no larger than this is parsed where it is
  /// shown, without the worker: the parse takes 2 to 9 ms a megabyte, within
  /// a frame, and costs the main isolate less than sending the bytes over
  /// and taking the parsed pieces back (a 1 MB page of text took 13 ms to
  /// put together from the worker's pieces against 2 ms to parse). Until a
  /// body arriving reaches this size or [streamAfter] passes, it is waited
  /// for whole.
  static const int wholeInPlaceBytes = 1536 * 1024;

  /// A page still arriving is shown once nothing more came for this long,
  /// or [streamHoldLimit] after it was staged: a body that streams in fast
  /// is shown whole, without the restyles of what keeps coming, and a slow
  /// one shows its top within a frame of its pieces stopping.
  static const Duration streamQuiet = Duration(milliseconds: 16);
  static const Duration streamHoldLimit = Duration(milliseconds: 100);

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
  /// paint, settled. For benchmarks and the host's own indicators.
  LoadTraceListener? onLoadTrace;

  /// Told when work that allocates and frees much memory outside the Dart
  /// heap has just ended: the load settled, a web font was unpacked and
  /// registered, the page let go of its caches or was discarded. Shaping,
  /// decoding and font loading leave their freed blocks with the C
  /// allocator, so a host may hand them back to the system here.
  void Function()? onScratchFreed;

  /// Takes the page on screen, frozen, when a navigation to a page of
  /// another key replaces it and it can be kept for back and forward. It
  /// cannot when it listens for `unload`, holds a socket open or was still
  /// loading files. Without a listener every page left is disposed.
  void Function(FrozenPage page)? onPageFrozen;

  /// The key the page on screen was loaded with, which a frozen page
  /// carries. A host renames the page by setting it, as a fragment link that
  /// adds a history entry for the same document does.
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

  /// The trace of the load in progress or the last one, or `null`.
  LoadTrace? get loadTrace => _trace;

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
  LoadTrace? _trace;
  Stopwatch? _loadClock;
  var _settledReported = false;

  FluffyDocument? _current;
  ScriptRuntime? _runtime;
  Canvas2dBackend? _canvases;
  PreviewImages? _images;
  InteractionController? _interaction;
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
  void fullscreenEnded() => _runtime?.fullscreenEnded();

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
    if (_created && _runtime == null) _startScripts(_traceOrNew());
    return _runtime;
  }

  LoadTrace _traceOrNew() => _trace ?? LoadTrace(_entryPath);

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
  /// A [pageKey] names the page for [onPageFrozen]: the page on screen is
  /// offered there when the new key differs from its own.
  void reload(
    String html, {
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
    final generation = ++_reloadGeneration;
    final clock = Stopwatch()..start();
    void begin(ParsedHtml? page) => _begin(
      html,
      page,
      clock,
      resetScroll: resetScroll,
      scroll: scroll,
      key: pageKey,
      leavingIdle: leavingIdle,
    );
    final worker = parseWorker;
    final offThread =
        worker != null && !worker.isClosed && html.length > wholeInPlaceBytes;
    if (!offThread) {
      begin(null);
      return;
    }
    unawaited(
      worker.parse(html).then((page) {
        if (generation == _reloadGeneration) begin(page);
      }),
    );
  }

  /// Loads a page from its [bytes], which [decode] turns into text. With a
  /// [parseWorker] and a page larger than [wholeInPlaceBytes] both happen on
  /// the worker; otherwise as [reload] does with the decoded text.
  void reloadBytes(
    Uint8List bytes,
    HtmlDecoder decode, {
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  }) {
    final worker = parseWorker;
    final offThread =
        worker != null && !worker.isClosed && bytes.length > wholeInPlaceBytes;
    if (!offThread) {
      reload(
        decode(bytes),
        entryPath: entryPath,
        resetScroll: resetScroll,
        scroll: scroll,
        pageKey: pageKey,
      );
      return;
    }
    final leavingIdle = _isIdle;
    _quietCurrent();
    if (entryPath != null) {
      _entryPath = entryPath;
      _beginPage();
    }
    _abandonStaged();
    dependencies.clear();
    _loadBytes(
      bytes,
      decode,
      generation: ++_reloadGeneration,
      clock: Stopwatch()..start(),
      resetScroll: resetScroll,
      scroll: scroll,
      key: pageKey,
      leavingIdle: leavingIdle,
    );
  }

  /// Whether the page on screen has everything it asked for, so a page
  /// replacing it may freeze it for back and forward.
  bool get _isIdle => _created && _filesIdle && _loading == null;

  /// A load started that replaces the page on screen: its timers,
  /// animation frames, observers and layout ahead of the view stop, so the
  /// frames until the next page shows are not spent on it. A frame of the
  /// old page held wiki's reload 37 ms while its sheet arrived.
  void _quietCurrent() {
    if (!_created) return;
    _runtime?.leave();
    _document.isLeaving = true;
  }

  /// Parses [bytes] on the worker when there is one and the page is large,
  /// here otherwise, and stages the page.
  void _loadBytes(
    Uint8List bytes,
    HtmlDecoder decode, {
    required int generation,
    required Stopwatch clock,
    required bool resetScroll,
    required bool leavingIdle,
    double? scroll,
    Object? key,
  }) {
    void begin(String html, ParsedHtml? page) => _begin(
      html,
      page,
      clock,
      resetScroll: resetScroll,
      scroll: scroll,
      key: key,
      leavingIdle: leavingIdle,
    );
    final worker = parseWorker;
    final offThread =
        worker != null && !worker.isClosed && bytes.length > wholeInPlaceBytes;
    if (!offThread) {
      begin(decode(bytes), null);
      return;
    }
    unawaited(
      worker.parseBytes(bytes, decode).then((page) {
        if (generation != _reloadGeneration) return;
        begin(page?.text ?? decode(bytes), page);
      }),
    );
  }

  /// Loads a page while its [body] downloads. Once the body is larger than
  /// [wholeInPlaceBytes], or after [streamAfter], it is decoded
  /// with what [decoder] makes and parsed on the [parseWorker] as it
  /// arrives: the files it names are asked for as soon as their elements
  /// are parsed, and the page is shown once its head is complete and what
  /// its first paint waits for is in, then grows as the rest arrives.
  /// Scripts run as the parser reaches them, seeing the nodes before them.
  /// A body that ends sooner, or a session without a worker, is loaded
  /// whole with [decodeWhole], as [reloadBytes] does. A host that already
  /// waited to see the body is large or slow passes a shorter
  /// [streamAfter].
  void reloadStream(
    Stream<List<int>> body, {
    required HtmlChunkDecoderFactory decoder,
    required HtmlDecoder decodeWhole,
    Duration streamAfter = PreviewSession.streamAfter,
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
    final load = StreamedLoad(
      generation: ++_reloadGeneration,
      clock: Stopwatch()..start(),
      decoder: decoder,
      decodeWhole: decodeWhole,
      resetScroll: resetScroll,
      leavingIdle: leavingIdle,
      scroll: scroll,
      key: pageKey,
    );
    _loading = load;
    load
      ..body = body.listen(
        (bytes) => _streamBytes(load, bytes),
        onDone: () => _streamEnded(load),
        onError: (Object _) => _streamEnded(load),
        cancelOnError: true,
      )
      ..decide = Timer(streamAfter, () => _startStreaming(load));
  }

  bool _isCurrentLoad(StreamedLoad load) =>
      identical(_loading, load) && load.generation == _reloadGeneration;

  void _streamBytes(StreamedLoad load, List<int> bytes) {
    if (!_isCurrentLoad(load)) return;
    final chunk = switch (bytes) {
      final Uint8List typed => typed,
      _ => Uint8List.fromList(bytes),
    };
    load.received.add(chunk);
    if (load.parse case final parse?) {
      parse.add(chunk);
      return;
    }
    if (load.received.length > wholeInPlaceBytes) _startStreaming(load);
  }

  /// Hands the body so far to the worker and the rest as it comes.
  void _startStreaming(StreamedLoad load) {
    load.decide?.cancel();
    final worker = parseWorker;
    final canStream =
        _isCurrentLoad(load) &&
        load.parse == null &&
        !load.ended &&
        worker != null &&
        !worker.isClosed;
    if (!canStream) return;
    final parse = worker.openStream(load.decoder);
    if (parse.hasFailed) return;
    load.parse = parse;
    parse
      ..onChunk = ((chunk) => _streamChunk(load, chunk))
      ..onFailed = (() => _streamFailed(load))
      ..add(load.received.toBytes());
  }

  void _streamEnded(StreamedLoad load) {
    if (!_isCurrentLoad(load) || load.ended) return;
    load
      ..ended = true
      ..decide?.cancel();
    if (load.parse case final parse?) {
      parse.close();
      return;
    }
    if (load.streamed != null) return;
    _loadWhole(load);
  }

  /// Loads the body that arrived in one piece, as [reloadBytes] does.
  void _loadWhole(StreamedLoad load) {
    _loading = null;
    _loadBytes(
      load.received.takeBytes(),
      load.decodeWhole,
      generation: load.generation,
      clock: load.clock,
      resetScroll: load.resetScroll,
      scroll: load.scroll,
      key: load.key,
      leavingIdle: load.leavingIdle,
    );
  }

  /// The worker could not parse the page: one not staged yet is parsed
  /// whole once it is in; one already staged keeps what was parsed.
  void _streamFailed(StreamedLoad load) {
    if (!_isCurrentLoad(load)) return;
    load.parse = null;
    final streamed = load.streamed;
    if (streamed == null) {
      if (load.ended) _loadWhole(load);
      return;
    }
    streamed.endEarly();
    _advanceStream(load);
  }

  /// A piece of the page came back from the worker: its files are asked for
  /// and its nodes added as far as scripts let the parser go.
  void _streamChunk(StreamedLoad load, ParsedChunk chunk) {
    if (!_isCurrentLoad(load)) return;
    final here = Stopwatch()..start();
    final streamed = load.streamed;
    switch (streamed) {
      case null:
        load
          ..early.add(chunk)
          ..head.write(chunk.text);
        // The head's files are asked for once it is parsed, after the
        // policies its `<meta>` elements declare are in force.
        if (chunk.inBody || chunk.done) _stageStreamed(load);
      case final StreamedHtml page:
        page.receive(chunk);
        _requestScanned(load, chunk, load.staged?.baseUrl ?? _baseUrl);
        _advanceStream(load);
    }
    _holdForMore(load);
    final trace = load.staged?.trace;
    if (trace == null) return;
    trace.parseHere += here.elapsed;
    if (chunk.done) trace.parse = load.clock.elapsed;
  }

  /// A piece came: a staged page waits [streamQuiet] for the next before
  /// it may be shown, and no more than [streamHoldLimit] in all.
  void _holdForMore(StreamedLoad load) {
    load
      ..quietReached = false
      ..quiet?.cancel()
      ..quiet = Timer(streamQuiet, () {
        load.quietReached = true;
        _reconsider(load);
      });
    if (load.staged != null && load.holdLimit == null) {
      load.holdLimit = Timer(streamHoldLimit, () {
        load.holdOver = true;
        _reconsider(load);
      });
    }
    _reconsider(load);
  }

  /// Shows the staged page of [load] if what its first paint waits for is
  /// in now.
  void _reconsider(StreamedLoad load) {
    final staged = load.staged;
    final waiting =
        staged != null &&
        _isCurrentLoad(load) &&
        identical(_staged, staged) &&
        !identical(_styling, staged);
    if (waiting && _gateOpen(staged)) _commit(staged);
  }

  /// Starts the downloads of what [chunk]'s nodes name, before the parser
  /// or script reaches them. What the head names is waited for before the
  /// first paint, as a browser does.
  void _requestScanned(
    StreamedLoad load,
    ParsedChunk chunk,
    String baseUrl, {
    PreviewImages? images,
  }) {
    final remote = _remote;
    // The pictures of the pieces that came before the page was staged go
    // through the page's images too, which take a picture another page
    // decoded rather than fetch it again.
    final pictures = images ?? load.staged?.images;
    for (final resource in chunk.resources) {
      if (resource.kind == ResourceKind.image && pictures != null) {
        pictures.preload(resource.reference);
        continue;
      }
      final address = _remoteUrl(resource.reference, baseUrl);
      if (resource.destination == 'font') {
        _pageFonts.preload(resource.reference);
      }
      if (remote == null || address == null) continue;
      if (resource.destination == 'script') {
        _scriptModes[address] = resource.module;
      }
      remote.request(address, destination: resource.destination);
      final isHeadSheet =
          resource.kind == ResourceKind.stylesheet && !chunk.inBody;
      if (resource.blocking || isHeadSheet) load.blockingFiles.add(address);
    }
  }

  /// Stages the page once its head is parsed.
  void _stageStreamed(StreamedLoad load) {
    final staged = _stage(
      load.head.toString(),
      clock: load.clock,
      resetScroll: load.resetScroll,
      scroll: load.scroll,
      key: load.key,
      leavingIdle: load.leavingIdle,
      load: load,
    );
    _show(staged);
  }

  /// Adds the nodes that arrived to the page, up to a script the parser
  /// waits for: on a staged page that script waits until the page is shown;
  /// on the page on screen it runs, and [ScriptRuntime.onParserUnblocked]
  /// brings the parser back here.
  void _advanceStream(StreamedLoad load) {
    final streamed = load.streamed;
    final staged = load.staged;
    if (streamed == null || staged == null || load.advancing) return;
    final document = staged.document;
    final shown = identical(_current, document) && _created;
    if (!shown && load.stoppedAtScript) return;
    load.advancing = true;
    final clock = Stopwatch()..start();
    try {
      while (streamed.hasWaitingNodes) {
        if (shown && (_runtime?.blocksParser ?? false)) break;
        final result = streamed.result;
        final scriptsBefore = result.scriptNodes.length;
        final stylesBefore = result.styleNodes.length;
        final linksBefore = result.linkNodes.length;
        final (:first, :blockingScript) = streamed.advance();
        if (!load.titled) _retitle(load, document);
        if (shown) {
          // What arrives after the first cascade waits to be styled until
          // something reads it, as the rest of a page loaded whole does.
          document.styles.parsedFrom(first);
          final scripts = result.scriptNodes.sublist(scriptsBefore);
          _parsedMore(first, scripts);
          final sheets = [
            ...result.styleNodes.sublist(stylesBefore),
            ...result.linkNodes.sublist(linksBefore),
          ]..sort();
          _sheetsParsed(document, sheets);
          document.notifyChanged();
        }
        if (blockingScript != DocumentArena.noNode && !shown) {
          load.stoppedAtScript = true;
          break;
        }
      }
    } finally {
      load.advancing = false;
    }
    staged.trace.parseHere += clock.elapsed;
    if (shown && streamed.isComplete) _finishStream(load);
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
    if (needsScripts) _startScripts(_traceOrNew());
  }

  void _retitle(StreamedLoad load, FluffyDocument document) {
    final found = _titleOf(document);
    if (found == null) return;
    load.titled = true;
    if (found == title) return;
    title = found;
    if (identical(_current, document)) _shownTitle = found;
    host.titleChanged(found);
  }

  /// The whole page is parsed and in the tree.
  void _finishStream(StreamedLoad load) {
    if (load.finished) return;
    load
      ..finished = true
      ..quiet?.cancel()
      ..holdLimit?.cancel();
    if (identical(_loading, load)) _loading = null;
    load.received.clear();
    final streamed = load.streamed;
    if (streamed != null && streamed.hasDeclarativeShadow) {
      final arena = _document.arena;
      arena.shadow.adoptDeclarative(0);
      arena.markDirty(0, DirtyFlags.all);
      _document.notifyChanged();
    }
    _runtime?.parsingDone();
    _checkSettled();
  }

  /// Stages the page, parsed already when [page] is given, and shows it now
  /// or once what its first paint waits for is in.
  void _begin(
    String html,
    ParsedHtml? page,
    Stopwatch clock, {
    required bool resetScroll,
    double? scroll,
    Object? key,
    bool leavingIdle = false,
  }) {
    final staged = _stage(
      html,
      page: page,
      clock: clock,
      resetScroll: resetScroll,
      scroll: scroll,
      key: key,
      leavingIdle: leavingIdle,
    );
    _show(staged);
  }

  /// Makes [staged] the page waiting to be shown, and shows it now when
  /// what its first paint waits for is in.
  void _show(StagedPage staged) {
    _staged = staged;
    _updateProgress();
    _report(LoadMilestone.started, staged.trace);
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
    _loading?.cancel();
    _loading = null;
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

  void _report(LoadMilestone milestone, LoadTrace trace) {
    final remote = _remote;
    if (remote != null) {
      trace
        ..filesRequested = remote.requestedCount
        ..filesArrived = remote.arrivedCount;
    }
    final document = _current;
    if (document != null && _trace == trace && _created) {
      trace
        ..style = Duration(microseconds: document.styleMicros)
        ..layout = Duration(microseconds: document.layoutMicros);
    }
    onLoadTrace?.call(milestone, trace);
  }

  /// Parses [html] into a document of its own, requests every file it names
  /// and, for a web page, the page's icon and title are known from here on.
  StagedPage _stage(
    String html, {
    required Stopwatch clock,
    required bool resetScroll,
    ParsedHtml? page,
    double? scroll,
    Object? key,
    bool leavingIdle = false,
    StreamedLoad? load,
  }) {
    _pageFonts.beginLoad();
    final here = Stopwatch()..start();
    final trace = LoadTrace(_entryPath);
    _trace = trace;
    _loadClock = clock;
    _settledReported = false;
    final baseUrl = _documentBase(html);
    _fonts.documentLang = _documentLang(html);
    _announcePolicies(html);
    _announceHints(html, baseUrl);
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
    switch ((page, load)) {
      case (final ParsedHtml parsedPage, _):
        document.adoptParsed(parsedPage);
      case (null, final StreamedLoad streamedLoad):
        final early = streamedLoad.early;
        for (final chunk in early) {
          _requestScanned(streamedLoad, chunk, baseUrl, images: images);
        }
        final streamed = document.beginStream(
          quirksMode: early.last.quirksMode ?? true,
        );
        for (final chunk in early) {
          streamed.receive(chunk);
        }
        early.clear();
        streamedLoad.streamed = streamed;
        // What arrived goes in up to the first script the parser waits
        // for, which runs once the page is shown.
        while (streamed.hasWaitingNodes) {
          final (first: _, :blockingScript) = streamed.advance();
          if (blockingScript == DocumentArena.noNode) continue;
          streamedLoad.stoppedAtScript = true;
          break;
        }
        blocking.addAll(streamedLoad.blockingFiles);
      case (null, null):
        document.parse(StringSourceText(html));
    }
    final result = document.parsed;
    if (result != null) _refuseStyles(document, result.styleNodes);
    if (_remote != null && result != null && load == null) {
      blocking.addAll(_requestFiles(document, result, images, baseUrl));
    }
    if (_remote == null && result != null) {
      _preloadLocal(document, result, images);
    }
    faviconUrl = _iconOf(document, baseUrl);
    final pageTitle = _titleOf(document);
    title = pageTitle ?? _fallbackTitle();
    if (pageTitle != null) host.titleChanged(pageTitle);
    trace
      ..parse = clock.elapsed
      ..parseHere = here.elapsed;
    final staged = StagedPage(
      document: document,
      images: images,
      baseUrl: baseUrl,
      entryPath: _entryPath,
      blockingScripts: blocking,
      trace: trace,
      clock: clock,
      parsedAt: clock.elapsed,
      resetScroll: resetScroll,
      scroll: scroll,
      key: key,
      leavingIdle: leavingIdle,
    );
    if (load != null) {
      load
        ..staged = staged
        ..titled = pageTitle != null;
      // Asking for the sheets is how the resolver starts their downloads.
      document.missingSheets();
    }
    return staged;
  }

  /// Starts every download the markup asks for, all at once: sheets and
  /// their imports, preloads, scripts and pictures. Returns the addresses
  /// of the scripts the parser would stop at in `<head>`.
  List<String> _requestFiles(
    FluffyDocument document,
    HtmlParseResult result,
    PreviewImages images,
    String baseUrl,
  ) {
    final remote = _remote;
    if (remote == null) return const [];
    // Asking for the sheets is how the resolver starts their downloads.
    document.missingSheets();
    final scanned = scanPage(document.arena, result);
    for (final (:reference, :destination) in scanned.preloads) {
      final address = _remoteUrl(reference, baseUrl);
      if (address != null) remote.request(address, destination: destination);
      if (destination == 'font') _pageFonts.preload(reference);
    }
    for (final src in scanned.scripts) {
      final address = _remoteUrl(src, baseUrl);
      if (address == null) continue;
      _scriptModes[address] = scanned.moduleScripts.contains(src);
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

  /// Starts the fonts the markup of a page read from disk preloads, so their
  /// time counts from the start of the page, and its pictures, so layout
  /// only reads their sizes.
  void _preloadLocal(
    FluffyDocument document,
    HtmlParseResult result,
    PreviewImages images,
  ) {
    final scanned = scanPage(document.arena, result);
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
    if (_loading case final load? when identical(load.staged, page)) {
      final arriving = !(load.streamed?.isFullyReceived ?? true);
      if (arriving && !load.quietReached && !load.holdOver) return false;
    }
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
    final trace = staged.trace;
    final clock = staged.clock;
    trace.fetchWait = clock.elapsed - staged.parsedAt;
    final previousScroll = controller.scrollY;
    _leaveCurrent(staged.key, idle: staged.leavingIdle);
    pageKey = staged.key;
    _shownEntryPath = staged.entryPath;
    _shownTitle = title;
    _shownFavicon = faviconUrl;
    _baseUrl = staged.baseUrl;
    _current = staged.document;
    _images = staged.images;
    _created = true;
    _trace = trace;
    // A page that just appeared is about to be scrolled, as a page that
    // moves is: its restyles are cut over frames and its observers wait
    // for them for a while, so the first wheel turns are not held; its
    // script tasks run on, which cutting short held flask's load 13 ms.
    _sinceMove
      ..reset()
      ..start();
    _create(staged);
    // A page still arriving goes on growing now that it is shown.
    if (_loading case final load? when identical(load.staged, staged)) {
      _advanceStream(load);
    }
    trace.committedAt = clock.elapsed;
    _updateProgress();
    find.refresh();
    controller.updateExtent(
      controller.contentHeight,
      controller.viewportHeight,
    );
    switch ((staged.scroll, staged.resetScroll)) {
      case (final double wanted, _):
        controller.restoreScroll(wanted);
      case (_, true):
        controller.scrollTo(0);
      case _:
        controller.scrollTo(previousScroll);
    }
    staged.document.onFirstPaint = () {
      trace.firstPaintAt = clock.elapsed;
      // Script and layout have run; their elements may use more fonts.
      _loadUsedFonts();
      _report(LoadMilestone.firstPaint, trace);
    };
    notifyListeners();
    _report(LoadMilestone.committed, trace);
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
    final trace = _trace;
    final clock = _loadClock;
    if (_settledReported || trace == null || clock == null || !_created) return;
    if (_staged != null || _loading != null) return;
    final remote = _remote;
    if (remote != null && remote.requestedCount != remote.arrivedCount) return;
    if (_stylesDirty || _sheetsParsing > 0) return;
    if (!(_runtime?.isDocumentComplete ?? true)) return;
    _settledReported = true;
    trace.settledAt = clock.elapsed;
    _report(LoadMilestone.settled, trace);
    onScratchFreed?.call();
  }

  /// A file finished downloading, or failed. Before the page is shown it may
  /// be the last one the first paint waits for; afterwards a stylesheet is
  /// added to the page and the rest is picked up where it is used.
  void _resourceArrived(String url, String destination) {
    if (destination == 'script') _compileOnArrival(url);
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

  /// A large stylesheet arrived for a page not shown yet: it is parsed on
  /// an isolate of its own while the page's other files come, and the page
  /// is styled once it is back, so styling the page for its first paint
  /// adopts the sheet instead of parsing it.
  void _parseAhead(StagedPage staged, String url) {
    final prepared = staged.document.preparedLinkedSheet(
      (href) => _remoteUrl(href, staged.baseUrl) == url,
    );
    final parsesAhead =
        prepared != null &&
        SheetParseWorker.shouldParse(prepared.length) &&
        !SheetCache.shared.holds(prepared);
    if (!parsesAhead) return;
    staged.sheetsParsing++;
    unawaited(
      SheetParseWorker.parseInto(SheetCache.shared, prepared).then((_) {
        staged.sheetsParsing--;
        if (!identical(_staged, staged) || identical(_styling, staged)) return;
        if (_gateOpen(staged)) _commit(staged);
      }),
    );
  }

  /// A stylesheet arrived for the page on screen: a large one is parsed
  /// on an isolate of its own first, so reading the page's sheets again
  /// only adopts it.
  void _sheetArrived(String url) {
    final document = _document;
    final prepared = document.preparedLinkedSheet(
      (href) => _remoteUrl(href, _baseUrl) == url,
    );
    final parsesAhead =
        prepared != null &&
        SheetParseWorker.shouldParse(prepared.length) &&
        !SheetCache.shared.holds(prepared);
    if (!parsesAhead) {
      _styleSheetsChanged();
      return;
    }
    _sheetsParsing++;
    unawaited(
      SheetParseWorker.parseInto(SheetCache.shared, prepared).then((_) {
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
    if (_pageNeedsScripts(document)) _startScripts(staged.trace);
    // The sheets were applied when the document loaded; only a script that
    // changed one needs them read again.
    if (_stylesDirty) _applySheetChanges();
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
    _startScripts(_traceOrNew());
    return _runtime;
  }

  /// Builds the script engine and the canvas backend for the page and runs
  /// its scripts.
  void _startScripts(LoadTrace trace) {
    final document = _document;
    final images = _images;
    if (images == null) return;
    JitWarmUp.run();
    final scriptClock = Stopwatch()..start();
    final runtime = ScriptRuntime(
      arena: document.arena,
      environment: _SessionEnvironment(this),
      styles: document.styles,
      baseUrl: switch (isRemoteDocument) {
        true => _entryPath,
        false => Uri.file(_entryPath).toString(),
      },
    );
    _runtime = runtime;
    document.scripts = runtime;
    _flushViolations(runtime);
    runtime
      ..allowsInlineScript = _inlineScriptJudge(document.arena)
      ..evalDirective = _evalJudge()
      ..clipboard = clipboardAccess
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
      ..onStyleSheetsChanged = _styleSheetsChanged
      ..onTitleChanged = _titleChanged
      ..onFocusRequest = ((node) => _interaction?.focusNode(node))
      ..onClickRequest = ((node) {
        final interaction = _interaction;
        if (interaction == null) return false;
        interaction.clickNode(node);
        return true;
      })
      ..onSubmitRequest = ((node) => _submitForm(node, DocumentArena.noNode))
      ..activeElement = (() => _interaction?.focused ?? DocumentArena.noNode)
      ..focusDelegate = ((root, {autofocusOnly = false}) =>
          _interaction?.focusDelegate(root, autofocusOnly: autofocusOnly) ??
          DocumentArena.noNode)
      ..hitTest = ((x, y) =>
          _interaction?.hitTest(x, y, controller.scrollY) ??
          _hitWithoutView(document, x, y))
      ..resolveScript = _readScript
      ..resolveModule = _readModule
      ..loadScriptAsync = _scriptLoader(trace, runtime, module: false)
      ..loadModuleAsync = _scriptLoader(trace, runtime, module: true)
      ..cookieReader = _readCookies
      ..cookieWriter = _writeCookie;
    runtime.fonts.host = PageFontsHost(_pageFonts, () {
      // A style a script just added counts, as it does in a browser.
      _flushSheetChanges();
      return _document.fontFaces;
    });
    runtime.window
      ..fetchHandler = _fetch
      ..fetchSyncHandler = ((url, method, body, headers) => _fetchLocal(url))
      ..socketConnector = switch ((_remote, openWebSocket)) {
        (null, _) => null,
        (_, null) => IoHostSocket.connect,
        (_, final open?) => (url, protocols) async => IoHostSocket.over(
          await open(Uri.parse(url), protocols),
        ),
      }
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
    final parsing = switch (_loading) {
      final StreamedLoad load when identical(load.staged?.document, document) =>
        load,
      _ => null,
    };
    runtime.onParserUnblocked = switch (parsing) {
      final StreamedLoad load => () => _advanceStream(load),
      null => null,
    };
    if (result != null) {
      runtime.runDocument(result, parsing: parsing != null);
    }
    trace.script += scriptClock.elapsed;
  }

  /// Starts a new page's files: those of the last one are forgotten, and
  /// their compiles with them.
  void _beginPage() {
    _remote?.beginPage();
    _scriptModes.clear();
    _compiling.clear();
  }

  /// Script files the page names, by address, and whether each is a module,
  /// as its element or preload says.
  final Map<String, bool> _scriptModes = {};

  /// Compiles on the [compileWorker] begun as script files arrived, by
  /// address, with whether each was compiled as a module.
  final Map<String, ({bool module, Future<CompiledScript?> code})> _compiling =
      {};

  /// Starts compiling a script file of the page on the worker as soon as it
  /// arrives, before the page or the parser reaches it, so it is ready when
  /// its turn comes.
  void _compileOnArrival(String url) {
    final worker = compileWorker;
    final remote = _remote;
    final module = _scriptModes[url];
    if (worker == null || worker.isClosed || remote == null || module == null) {
      return;
    }
    if (_compiling.containsKey(url)) return;
    final bytes = remote.bytesIfDone(url);
    if (bytes == null || !worker.takes(bytes.length)) return;
    const threshold = defaultLazyBodyThreshold;
    if (_knowsCode(bytes, module: module, lazyThreshold: threshold)) return;
    _compiling[url] = (
      module: module,
      code: worker.compileBytes(
        bytes,
        module: module,
        lazyThreshold: threshold,
      ),
    );
  }

  /// Whether the code of a script is had here already, in memory or in a
  /// store that kept it, so the worker need not compile it. Told here
  /// rather than by the worker: asking back would hold the compile, and
  /// then the script, until this isolate is free to answer, which on
  /// react.dev was after the first frame and a script's timers, 40 to
  /// 60 ms later.
  bool _knowsCode(
    Uint8List bytes, {
    required bool module,
    required int lazyThreshold,
  }) {
    final mode = switch (module) {
      true => CodeMode.module,
      false => CodeMode.script,
    };
    final key = CodeKey.ofBytes(bytes, mode, lazyThreshold);
    return switch (_runtime?.vm.codeCache ?? MemoryCodeCache.shared) {
      final MemoryCodeCache cache => cache.knows(key),
      final ScriptCodeCache other => other.lookup(key) != null,
    };
  }

  /// The text of a script the page names, when it is at hand and small
  /// enough to compile here; a large one goes through [_scriptLoader] so
  /// it is compiled on the [compileWorker].
  String? _readScript(String src) {
    final remote = _remote;
    final address = _remoteUrl(src, _baseUrl);
    if (remote != null &&
        address != null &&
        _compilesElsewhere(remote, address)) {
      return null;
    }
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

  bool _compilesElsewhere(RemoteResources remote, String address) {
    final worker = compileWorker;
    if (worker == null || worker.isClosed) return false;
    if (_compiling.containsKey(address)) return true;
    final bytes = remote.bytesIfDone(address);
    return bytes != null && ScriptCompileWorker.shouldCompile(bytes.length);
  }

  /// How a script that is not at hand is fetched: through the page's file
  /// cache, so a file the preload scan started is not asked for twice. A
  /// large one is compiled on the [compileWorker], as a [module] or a
  /// classic script, before it is handed over. Time spent running what
  /// arrives counts as script time.
  void Function(String, void Function(String?))? _scriptLoader(
    LoadTrace trace,
    ScriptRuntime runtime, {
    required bool module,
  }) {
    final remote = _remote;
    if (remote == null) return null;
    void hand(void Function(String?) done, String? text) {
      final clock = Stopwatch()..start();
      done(text);
      trace.script += clock.elapsed;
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
          final worker = compileWorker;
          final early = _compiling[address];
          final threshold = runtime.vm.lazyBodyThreshold;
          // A small script wanted now compiles here: the round trip to the
          // worker would hold the page's next script longer than the
          // compile takes. One the worker began on arrival is taken, and
          // one whose code is had here runs at once.
          final offThread =
              bytes != null &&
              worker != null &&
              (early != null ||
                  (ScriptCompileWorker.shouldCompile(bytes.length) &&
                      !_knowsCode(
                        bytes,
                        module: module,
                        lazyThreshold: threshold,
                      )));
          if (!offThread) {
            hand(done, switch (bytes) {
              final Uint8List loaded => utf8.decode(
                loaded,
                allowMalformed: true,
              ),
              null => null,
            });
            return;
          }
          final compiled = await switch (early) {
            (module: final kind, :final code)
                when kind == module && threshold == defaultLazyBodyThreshold =>
              code,
            _ => worker.compileBytes(
              bytes,
              module: module,
              lazyThreshold: threshold,
            ),
          };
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

  static final RegExp _linkTag = RegExp(r'<link\b[^>]*>', caseSensitive: false);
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
    for (final tag in _metaTag.allMatches(_headOf(html))) {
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

  static final RegExp _linkAttribute = RegExp(
    r'''\b(rel|href|as)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );

  /// The address of the web page being shown, once its hints went out.
  String? _hintedFor;

  /// Reports the `<link rel>` hints of the page's head. This reads the text
  /// rather than the parsed tree so the hints go out before the stylesheets
  /// and scripts of the same page are requested.
  void _announceHints(String html, String baseUrl) {
    final receiver = hints;
    if (receiver == null || !isRemoteDocument || _hintedFor == _entryPath) {
      return;
    }
    _hintedFor = _entryPath;
    final page = Uri.tryParse(_entryPath);
    if (page == null) return;
    final head = _headOf(html);
    for (final tag in _linkTag.allMatches(head)) {
      final attributes = <String, String>{};
      for (final match in _linkAttribute.allMatches(tag.group(0) ?? '')) {
        final name = (match.group(1) ?? '').toLowerCase();
        attributes[name] =
            match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      }
      final kinds = (attributes['rel'] ?? '').toLowerCase().split(
        RegExp(r'\s+'),
      );
      final href = attributes['href']?.trim() ?? '';
      if (href.isEmpty) continue;
      final target = switch (_remoteUrl(href, baseUrl)) {
        final String address => Uri.tryParse(address),
        null => null,
      };
      if (target == null) continue;
      final destination = attributes['as']?.toLowerCase() ?? 'empty';
      for (final kind in kinds) {
        switch (kind) {
          case 'preconnect':
            receiver.hint(page, target, ResourceHintKind.preconnect);
          case 'dns-prefetch':
            receiver.hint(page, target, ResourceHintKind.dnsPrefetch);
          case 'preload':
            receiver.hint(
              page,
              target,
              ResourceHintKind.preload,
              destination: destination,
            );
          case 'modulepreload':
            receiver.hint(
              page,
              target,
              ResourceHintKind.preload,
              destination: 'script',
            );
          case 'prefetch':
            receiver.hint(page, target, ResourceHintKind.prefetch);
        }
      }
    }
  }

  void _linkHovered(String href) {
    final receiver = hints;
    if (receiver == null || !isRemoteDocument) return;
    final page = Uri.tryParse(_entryPath);
    final address = _remoteUrl(href, null);
    if (page == null || address == null) return;
    final target = Uri.tryParse(address);
    if (target != null) receiver.linkHovered(page, target);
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

  /// The address relative references resolve against. A web page may move it
  /// with `<base href>`, which has to be known before anything loads.
  /// The markup before `<body`, found without lowercasing a copy of the
  /// whole page.
  static String _headOf(String html) {
    var at = html.indexOf('<');
    while (at >= 0 && at + 5 <= html.length) {
      final isBody =
          html.codeUnitAt(at + 1) | 0x20 == 0x62 &&
          html.codeUnitAt(at + 2) | 0x20 == 0x6F &&
          html.codeUnitAt(at + 3) | 0x20 == 0x64 &&
          html.codeUnitAt(at + 4) | 0x20 == 0x79;
      if (isBody) return html.substring(0, at);
      at = html.indexOf('<', at + 1);
    }
    return html;
  }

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

  String _documentBase(String html) {
    if (!isRemoteDocument) return _entryPath;
    final match = _baseTag.firstMatch(_headOf(html));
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
    _applySheetChanges();
    _document.notifyChanged();
    // The load may have waited only for this.
    _checkSettled();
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
    _document.reloadStyles();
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

  /// Hands the page on screen to [onPageFrozen] when a page of another key
  /// replaces it and it can be kept, or disposes it.
  void _leaveCurrent(Object? nextKey, {required bool idle}) {
    final keep = onPageFrozen;
    final current = _current;
    final runtime = _runtime;
    final isOtherPage = pageKey != null && pageKey != nextKey;
    final blocked = runtime?.blocksPageCache ?? false;
    final canKeep = _created && idle && isOtherPage && !blocked;
    if (keep == null || current == null || !canKeep) {
      _disposeCurrent();
      return;
    }
    final images = _images;
    if (images == null) {
      _disposeCurrent();
      return;
    }
    _freezing = true;
    try {
      runtime?.freeze();
    } finally {
      _freezing = false;
    }
    current.releaseCaches();
    final page = FrozenPage(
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
    _created = false;
    keep(page);
  }

  /// Shows [page] again, as back and forward do, in place of the page on
  /// screen, which is frozen for [onPageFrozen] or disposed. A load waiting
  /// to be shown is dropped. The page keeps its layout and scroll position;
  /// its scripts hear `pageshow` with `persisted` set.
  void restorePage(FrozenPage page) {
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
    _trace = null;
    _loadClock = null;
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
      _loading != null ||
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
    _trace = null;
    _loadClock = null;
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
    }
    _current?.dispose();
    _current = null;
    _created = false;
  }

  /// Hooks the interaction controller the view created, for script requests.
  void attachInteraction(InteractionController interaction) {
    _interaction = interaction;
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
    _remote?.dispose();
    _disposeCurrent();
    find.dispose();
    loadProgress.dispose();
    controller.dispose();
    super.dispose();
  }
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
    final metrics = BoxMetrics(_document.layout.style(node), offset);
    final client = offset - metrics.borderLeft - metrics.borderRight;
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
  DomBox clientBox(int node) {
    final geometry = _geometryFor(node);
    if (geometry == null) return (x: 0, y: 0, width: 0, height: 0);
    return _box(geometry.clientBox(node));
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
    if (!engine.style(node).clipsContent && !isBody) return null;
    _document.layoutFor(node);
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(engine.style(node), box.width);
    final clientWidth = box.width - metrics.borderLeft - metrics.borderRight;
    final clientHeight = box.height - metrics.borderTop - metrics.borderBottom;
    final range = switch (isBody) {
      true => _bodyRange(engine, node, metrics, clientWidth, clientHeight),
      false => engine.maxScroll(node),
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
