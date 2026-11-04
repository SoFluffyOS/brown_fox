import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/src/frozen_page.dart';
import 'package:lumide_html_preview_turbo/src/hint_reader.dart';
import 'package:lumide_html_preview_turbo/src/load_trace.dart';
import 'package:lumide_html_preview_turbo/src/load_tracer.dart';
import 'package:lumide_html_preview_turbo/src/resource_hints.dart';
import 'package:lumide_html_preview_turbo/src/script_compiles.dart';
import 'package:lumide_html_preview_turbo/src/stream_loading.dart';

/// Loads pages the way a browser tab wants them: a large or still arriving
/// page is parsed on a [parseWorker] and shown as it grows, script files
/// compile on a [compileWorker] as they arrive, large stylesheets parse on
/// an isolate of their own, `<link rel>` hints go to [hints], each load is
/// traced, and a page a navigation leaves can be kept for back and forward
/// through [onPageFrozen].
///
/// One loader serves one session: pass it as `PreviewSession(loader: ...)`.
/// The host owns and closes the workers.
final class TurboPageLoader extends PageLoader {
  TurboPageLoader({
    this.parseWorker,
    this.compileWorker,
    this.hints,
    this.onPageFrozen,
    LoadTraceListener? onLoadTrace,
  }) : _compiles = ScriptCompiles(compileWorker) {
    _tracer.onTrace = onLoadTrace;
  }

  /// Where a page is decoded and parsed when it is still arriving, or larger
  /// than [wholeInPlaceBytes], so the session's isolate stays free for
  /// input meanwhile; without it every page is parsed there.
  final HtmlParseWorker? parseWorker;

  /// Where script files of [ScriptCompileWorker.minimumLength] bytes or
  /// more are decoded, parsed and compiled as they arrive, so the session's
  /// isolate only runs them; without it every script compiles there.
  final ScriptCompileWorker? compileWorker;

  /// Where `<link rel="preconnect">` and the like, and links the pointer is
  /// over, are reported; web pages only.
  final ResourceHints? hints;

  /// Takes the page on screen, frozen, when a navigation to a page of
  /// another key replaces it and it can be kept for back and forward. It
  /// cannot when it listens for `unload`, holds a socket open or was still
  /// loading files. Without a listener every page left is disposed.
  void Function(FrozenPage page)? onPageFrozen;

  /// A page no larger than this is parsed where it is shown.
  static const int wholeInPlaceBytes = StreamLoading.wholeInPlaceBytes;

  /// How long a small body may take before it is parsed as it arrives.
  static const Duration streamAfter = StreamLoading.streamAfter;

  final ScriptCompiles _compiles;
  final LoadTracer _tracer = LoadTracer();
  LoaderSession? _session;
  StreamLoading? _streams;
  HintReader? _hintReader;

  /// Told when a page load reaches a milestone, with where its time went.
  LoadTraceListener? get onLoadTrace => _tracer.onTrace;
  set onLoadTrace(LoadTraceListener? listener) => _tracer.onTrace = listener;

  /// The trace of the load in progress or the last one, or `null`.
  LoadTrace? get loadTrace => _tracer.trace;

  /// The session this loader serves.
  LoaderSession get session => switch (_session) {
    final LoaderSession attached => attached,
    null => throw StateError('The loader serves no session yet'),
  };

  @override
  void attach(LoaderSession session) {
    if (_session != null) {
      throw StateError('A TurboPageLoader serves one session');
    }
    _session = session;
    _streams = StreamLoading(
      session: session,
      worker: parseWorker,
      tracer: _tracer,
      compiles: _compiles,
    );
    if (hints case final ResourceHints receiver) {
      _hintReader = HintReader(receiver);
    }
  }

  @override
  void dispose() => _streams?.abandon();

  bool get _canParseAway => switch (parseWorker) {
    final HtmlParseWorker worker => !worker.isClosed,
    null => false,
  };

  @override
  Future<ParsedHtml?>? parse(String html) {
    final worker = parseWorker;
    final away = _canParseAway && html.length > wholeInPlaceBytes;
    if (worker == null || !away) return null;
    return worker.parse(html);
  }

  @override
  Future<ParsedHtml?>? parseBytes(Uint8List bytes, HtmlDecoder decode) {
    final worker = parseWorker;
    final away = _canParseAway && bytes.length > wholeInPlaceBytes;
    if (worker == null || !away) return null;
    return worker.parseBytes(bytes, decode);
  }

  @override
  bool loadStream(Stream<List<int>> body, StreamLoad load) =>
      _streams?.start(body, load) ?? false;

  @override
  bool get isLoading => _streams?.loading != null;

  @override
  bool holdsFirstPaint(StagedPage page) =>
      _streams?.holdsFirstPaint(page) ?? false;

  @override
  void pageShown(StagedPage page) => _streams?.shown(page);

  @override
  void Function()? parserResumer(FluffyDocument document) =>
      _streams?.resumerOf(document);

  @override
  void abandon() => _streams?.abandon();

  @override
  void pageBegins() {
    _compiles.clear();
    _tracer.clear();
  }

  @override
  void loadStarted() => _tracer.started();

  @override
  void parsed(Duration here) => _tracer.parsed(session.entryPath, here);

  @override
  void milestone(LoadMilestone milestone) =>
      _tracer.reached(milestone, session);

  @override
  void scriptRan(Duration spent) => _tracer.scriptRan(spent);

  @override
  void scriptsStarting() => JitWarmUp.run();

  @override
  void scriptRequested(String address, {required bool module}) =>
      _compiles.named(address, module: module);

  @override
  void fileArrived(String address, String destination) {
    if (destination == 'script') _compiles.arrived(session, address);
  }

  @override
  bool compilesElsewhere(String address) =>
      _compiles.elsewhere(session, address);

  @override
  Future<CompiledScript?>? compile(
    String address,
    Uint8List bytes, {
    required bool module,
    required int lazyThreshold,
  }) => _compiles.compile(
    session,
    address,
    bytes,
    module: module,
    lazyThreshold: lazyThreshold,
  );

  /// A large sheet is parsed on an isolate of its own while the page's
  /// other files come, so styling the page adopts it.
  @override
  Future<void>? parseSheetAhead(String? Function() prepared) {
    final text = prepared();
    final parsesAhead =
        text != null &&
        SheetParseWorker.shouldParse(text.length) &&
        !SheetCache.shared.holds(text);
    if (text == null || !parsesAhead) return null;
    return SheetParseWorker.parseInto(SheetCache.shared, text);
  }

  @override
  void headRead(String html, String baseUrl) =>
      _hintReader?.headRead(session, html, baseUrl);

  @override
  void linkHovered(String href) => _hintReader?.linkHovered(session, href);

  @override
  bool keepLeavingPage(Object? nextKey, {required bool idle}) {
    final keep = onPageFrozen;
    final key = session.pageKey;
    final isOtherPage = key != null && key != nextKey;
    final blocked = session.shownRuntime?.blocksPageCache ?? false;
    if (keep == null || !idle || !isOtherPage || blocked) return false;
    final page = session.detachShown();
    if (page == null) return false;
    keep(FrozenPage(page));
    return true;
  }

  /// Shows [page] again, as back and forward do, in place of the page on
  /// screen, which is frozen for [onPageFrozen] or disposed. A load waiting
  /// to be shown is dropped. The page keeps its layout and scroll position;
  /// its scripts hear `pageshow` with `persisted` set.
  void restorePage(FrozenPage page) => session.restore(page.page);
}
