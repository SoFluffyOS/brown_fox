import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/src/load_tracer.dart';
import 'package:lumide_html_preview_turbo/src/script_compiles.dart';
import 'package:lumide_html_preview_turbo/src/streamed_load.dart';

/// Loads a page while its body downloads. Once the body is larger than
/// [wholeInPlaceBytes], or after [streamAfter], it is decoded and parsed on
/// the [worker] as it arrives: the files it names are asked for as soon as
/// their elements are parsed, and the page is shown once its head is
/// complete and what its first paint waits for is in, then grows as the
/// rest arrives. Scripts run as the parser reaches them, seeing the nodes
/// before them. A body that ends sooner is loaded whole.
final class StreamLoading {
  StreamLoading({
    required this.session,
    required this.worker,
    required this.tracer,
    required this.compiles,
  });

  final LoaderSession session;
  final HtmlParseWorker? worker;
  final LoadTracer tracer;
  final ScriptCompiles compiles;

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

  /// The page whose body is still downloading and being parsed, staged or
  /// on screen.
  StreamedLoad? loading;

  /// Whether the worker is there to parse a page.
  bool get _hasWorker => switch (worker) {
    final HtmlParseWorker parser => !parser.isClosed,
    null => false,
  };

  /// Takes [body] over; `false` when there is no worker, so the session
  /// loads the page once it is all here.
  bool start(Stream<List<int>> body, StreamLoad request) {
    if (!_hasWorker) return false;
    final ticket = session.beginLoad(
      entryPath: request.entryPath,
      resetScroll: request.resetScroll,
      scroll: request.scroll,
      pageKey: request.pageKey,
    );
    final load = StreamedLoad(
      ticket: ticket,
      decoder: request.decoder,
      decodeWhole: request.decodeWhole,
    );
    loading = load;
    load
      ..body = body.listen(
        (bytes) => _bytes(load, bytes),
        onDone: () => _ended(load),
        onError: (Object _) => _ended(load),
        cancelOnError: true,
      )
      ..decide = Timer(
        request.streamAfter ?? streamAfter,
        () => _startStreaming(load),
      );
    return true;
  }

  /// Drops the load in progress.
  void abandon() {
    loading?.cancel();
    loading = null;
  }

  bool _isCurrent(StreamedLoad load) =>
      identical(loading, load) && session.isCurrent(load.ticket);

  void _bytes(StreamedLoad load, List<int> bytes) {
    if (!_isCurrent(load)) return;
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
    final parser = worker;
    final canStream =
        _isCurrent(load) &&
        load.parse == null &&
        !load.ended &&
        parser != null &&
        !parser.isClosed;
    if (!canStream) return;
    final parse = parser.openStream(load.decoder);
    if (parse.hasFailed) return;
    load.parse = parse;
    parse
      ..onChunk = ((chunk) => _chunk(load, chunk))
      ..onFailed = (() => _failed(load))
      ..add(load.received.toBytes());
  }

  void _ended(StreamedLoad load) {
    if (!_isCurrent(load) || load.ended) return;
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

  /// Loads the body that arrived in one piece, as `reloadBytes` does.
  void _loadWhole(StreamedLoad load) {
    loading = null;
    session.loadBytes(load.received.takeBytes(), load.decodeWhole, load.ticket);
  }

  /// The worker could not parse the page: one not staged yet is parsed
  /// whole once it is in; one already staged keeps what was parsed.
  void _failed(StreamedLoad load) {
    if (!_isCurrent(load)) return;
    load.parse = null;
    final streamed = load.streamed;
    if (streamed == null) {
      if (load.ended) _loadWhole(load);
      return;
    }
    streamed.endEarly();
    advance(load);
  }

  /// A piece of the page came back from the worker: its files are asked for
  /// and its nodes added as far as scripts let the parser go.
  void _chunk(StreamedLoad load, ParsedChunk chunk) {
    if (!_isCurrent(load)) return;
    final here = Stopwatch()..start();
    final streamed = load.streamed;
    switch (streamed) {
      case null:
        load
          ..early.add(chunk)
          ..head.write(chunk.text);
        // The head's files are asked for once it is parsed, after the
        // policies its `<meta>` elements declare are in force.
        if (chunk.inBody || chunk.done) _stage(load);
      case final StreamedHtml page:
        page.receive(chunk);
        _request(load, chunk, load.staged?.baseUrl ?? session.baseUrl);
        advance(load);
    }
    _holdForMore(load);
    final trace = tracer.trace;
    if (load.staged == null || trace == null) return;
    trace.parseHere += here.elapsed;
    if (chunk.done) trace.parse = tracer.elapsed;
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
    if (staged != null && _isCurrent(load)) session.reconsider(staged);
  }

  /// Whether [page], a page still arriving, waits for more before it shows.
  bool holdsFirstPaint(StagedPage page) {
    final load = loading;
    if (load == null || !identical(load.staged, page)) return false;
    final arriving = !(load.streamed?.isFullyReceived ?? true);
    return arriving && !load.quietReached && !load.holdOver;
  }

  /// Starts the downloads of what [chunk]'s nodes name, before the parser
  /// or script reaches them. What the head names is waited for before the
  /// first paint, as a browser does.
  void _request(
    StreamedLoad load,
    ParsedChunk chunk,
    String baseUrl, {
    PreviewImages? images,
  }) {
    // The pictures of the pieces that came before the page was staged go
    // through the page's images too, which take a picture another page
    // decoded rather than fetch it again.
    final pictures = images ?? load.staged?.images;
    for (final resource in chunk.resources) {
      if (resource.kind == ResourceKind.image && pictures != null) {
        pictures.preload(resource.reference);
        continue;
      }
      final destination = resource.destination;
      if (destination == 'script') {
        if (session.remoteUrl(resource.reference, baseUrl) case final url?) {
          compiles.named(url, module: resource.module);
        }
      }
      final address = session.requestFile(
        resource.reference,
        baseUrl,
        destination: destination,
      );
      if (address == null) continue;
      final isHeadSheet =
          resource.kind == ResourceKind.stylesheet && !chunk.inBody;
      if (resource.blocking || isHeadSheet) load.blockingFiles.add(address);
    }
  }

  /// Stages the page once its head is parsed.
  void _stage(StreamedLoad load) {
    final staged = session.stage(
      load.head.toString(),
      load.ticket,
      fill: (document, images, baseUrl) {
        final early = load.early;
        for (final chunk in early) {
          _request(load, chunk, baseUrl, images: images);
        }
        final streamed = document.beginStream(
          quirksMode: early.last.quirksMode ?? true,
        );
        for (final chunk in early) {
          streamed.receive(chunk);
        }
        early.clear();
        load.streamed = streamed;
        // What arrived goes in up to the first script the parser waits
        // for, which runs once the page is shown.
        while (streamed.hasWaitingNodes) {
          final (first: _, :blockingScript) = streamed.advance();
          if (blockingScript == DocumentArena.noNode) continue;
          load.stoppedAtScript = true;
          break;
        }
        return [...load.blockingFiles];
      },
    );
    load
      ..staged = staged
      ..titled = session.retitle(staged.document);
    session.show(staged);
  }

  /// [page] is on screen: a page still arriving goes on growing.
  void shown(StagedPage page) {
    if (loading case final load? when identical(load.staged, page)) {
      advance(load);
    }
  }

  /// What brings the parser of [document] back after a script, while it
  /// still arrives.
  void Function()? resumerOf(FluffyDocument document) {
    if (loading case final load?
        when identical(load.staged?.document, document)) {
      return () => advance(load);
    }
    return null;
  }

  /// Adds the nodes that arrived to the page, up to a script the parser
  /// waits for: on a staged page that script waits until the page is shown;
  /// on the page on screen it runs, and the script engine brings the parser
  /// back here once it ran.
  void advance(StreamedLoad load) {
    final streamed = load.streamed;
    final staged = load.staged;
    if (streamed == null || staged == null || load.advancing) return;
    final document = staged.document;
    final shown = session.isShown(document);
    if (!shown && load.stoppedAtScript) return;
    load.advancing = true;
    final clock = Stopwatch()..start();
    try {
      while (streamed.hasWaitingNodes) {
        if (shown && (session.shownRuntime?.blocksParser ?? false)) break;
        final result = streamed.result;
        final scriptsBefore = result.scriptNodes.length;
        final stylesBefore = result.styleNodes.length;
        final linksBefore = result.linkNodes.length;
        final (:first, :blockingScript) = streamed.advance();
        if (!load.titled) load.titled = session.retitle(document);
        if (shown) {
          session.grew(
            document,
            first: first,
            scripts: result.scriptNodes.sublist(scriptsBefore),
            sheets: [
              ...result.styleNodes.sublist(stylesBefore),
              ...result.linkNodes.sublist(linksBefore),
            ]..sort(),
          );
        }
        if (blockingScript != DocumentArena.noNode && !shown) {
          load.stoppedAtScript = true;
          break;
        }
      }
    } finally {
      load.advancing = false;
    }
    final trace = tracer.trace;
    if (trace != null) trace.parseHere += clock.elapsed;
    if (shown && streamed.isComplete) _finish(load);
  }

  /// The whole page is parsed and in the tree.
  void _finish(StreamedLoad load) {
    if (load.finished) return;
    load
      ..finished = true
      ..quiet?.cancel()
      ..holdLimit?.cancel();
    if (identical(loading, load)) loading = null;
    load.received.clear();
    final declarativeShadow = load.streamed?.hasDeclarativeShadow ?? false;
    session.parsingDone(declarativeShadow: declarativeShadow);
  }
}
