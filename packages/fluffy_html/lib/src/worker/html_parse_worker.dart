import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';
import 'package:fluffy_html/src/stream/stream.dart';
import 'package:fluffy_html/src/worker/parsed_html.dart';

/// Turns the bytes of a page into text, on the worker. It must be a
/// top-level or static function, or a closure over sendable values only.
typedef HtmlDecoder = String Function(Uint8List bytes);

/// A long-lived isolate that decodes and parses pages, so the isolate that
/// shows them stays free for input while a large page is parsed.
///
/// The worker keeps a copy of [AtomTable.shared], brought up to date with
/// every request, so its ids agree with the tables documents are made from.
/// Below [minimumLength] code units the hop costs more than the parse saves
/// and [shouldParse] says so; `innerHTML` and other script-made markup are
/// always parsed where they are needed.
final class HtmlParseWorker {
  HtmlParseWorker._(
    this._isolate,
    this._requests,
    this._port,
    Stream<Object?> replies,
  ) {
    _replies = replies.listen(_answered);
  }

  /// Markup shorter than this is parsed where it is needed: about 1.5 ms of
  /// parse, near what the hop to the worker and back costs in a cold VM.
  static const int minimumLength = 64 * 1024;

  final Isolate _isolate;
  final SendPort _requests;
  final ReceivePort _port;
  late final StreamSubscription<Object?> _replies;
  final Map<int, Completer<ParsedHtml?>> _pending = {};
  final Map<int, HtmlParseStream> _streams = {};
  var _nextId = 0;
  var _sharedSent = 0;
  var _closed = false;

  /// Starts the worker isolate.
  static Future<HtmlParseWorker> spawn() async {
    final port = ReceivePort('html parse worker');
    final replies = port.asBroadcastStream();
    final handshake = replies.firstWhere((message) => message is SendPort);
    final isolate = await Isolate.spawn(
      _workerMain,
      port.sendPort,
      debugName: 'html parse worker',
    );
    final requests = await handshake;
    if (requests is! SendPort) throw StateError('no worker port');
    return HtmlParseWorker._(isolate, requests, port, replies);
  }

  /// Whether [length] code units of markup are worth the hop.
  static bool shouldParse(int length) => length >= minimumLength;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// How many parses and streams were sent to the worker.
  int get requests => _nextId;

  /// Parses [html] on the worker. Completes with `null` when the worker
  /// could not parse it, or was closed; the caller then parses it itself.
  Future<ParsedHtml?> parse(String html) => _send(html, null, null);

  /// Decodes [bytes] with [decode] and parses the text, both on the worker.
  Future<ParsedHtml?> parseBytes(Uint8List bytes, HtmlDecoder decode) =>
      _send(null, bytes, decode);

  Future<ParsedHtml?> _send(
    String? html,
    Uint8List? bytes,
    HtmlDecoder? decode,
  ) {
    if (_closed) return Future.value();
    final id = _nextId++;
    final completer = Completer<ParsedHtml?>();
    _pending[id] = completer;
    final (names, length) = _sharedUpdate();
    _requests.send(
      _ParseRequest(
        id: id,
        html: html,
        bytes: bytes,
        decode: decode,
        sharedNames: names,
        sharedLength: length,
      ),
    );
    return completer.future;
  }

  /// The names added to the shared table since the last request, and its
  /// length with them.
  (List<String>, int) _sharedUpdate() {
    final shared = AtomTable.shared;
    final names = shared.namesFrom(_sharedSent);
    _sharedSent = shared.length;
    return (names, shared.length);
  }

  /// Starts parsing a page that is still downloading: bytes given to the
  /// stream's [HtmlParseStream.add] are decoded with what [decoder] makes
  /// and parsed on the worker, and each piece comes back as a [ParsedChunk]
  /// through [HtmlParseStream.onChunk]. A closed worker fails the stream at
  /// once.
  HtmlParseStream openStream(HtmlChunkDecoderFactory decoder) {
    final id = _nextId++;
    final stream = HtmlParseStream._(this, id);
    if (_closed) {
      stream._failed = true;
      return stream;
    }
    _streams[id] = stream;
    final (names, length) = _sharedUpdate();
    _requests.send(
      _StreamOpen(id, decoder, sharedNames: names, sharedLength: length),
    );
    return stream;
  }

  void _streamSend(HtmlParseStream stream, Object message) {
    if (_closed || !_streams.containsKey(stream._id)) return;
    _requests.send(message);
  }

  void _streamDone(HtmlParseStream stream) {
    if (_streams.remove(stream._id) == null || _closed) return;
    _requests.send(_StreamCancel(stream._id));
  }

  void _answered(Object? message) {
    switch (message) {
      case _ParseResponse(:final id, :final parsed):
        _pending.remove(id)?.complete(parsed);
      case _StreamReply(:final id, :final chunk):
        final stream = _streams[id];
        if (stream == null) return;
        if (chunk == null || chunk.done) _streams.remove(id);
        stream._replied(chunk);
    }
  }

  /// Stops the worker. Parses still waiting complete with `null`.
  void close() {
    if (_closed) return;
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    unawaited(_replies.cancel());
    _port.close();
    for (final waiting in _pending.values) {
      waiting.complete();
    }
    _pending.clear();
    final streams = List.of(_streams.values);
    _streams.clear();
    for (final stream in streams) {
      stream._replied(null);
    }
  }
}

/// A page being parsed on the [HtmlParseWorker] while it downloads. Give it
/// the bytes as they arrive, then [close] it; each parsed piece comes to
/// [onChunk], the last with [ParsedChunk.done] set. [onFailed] hears when
/// the worker could not parse it, after which nothing more comes.
final class HtmlParseStream {
  HtmlParseStream._(this._worker, this._id);

  final HtmlParseWorker _worker;
  final int _id;
  var _closed = false;
  var _failed = false;
  var _finished = false;

  /// Told about each parsed piece, in order.
  void Function(ParsedChunk chunk)? onChunk;

  /// Told once when the parse failed or the worker closed before the end.
  void Function()? onFailed;

  /// Whether the parse failed; the caller then parses the page itself.
  bool get hasFailed => _failed;

  /// Hands [bytes] to the parse.
  void add(Uint8List bytes) {
    if (_closed || _failed) return;
    _worker._streamSend(this, _StreamData(_id, bytes));
  }

  /// Says every byte is in; the last chunk follows.
  void close() {
    if (_closed || _failed) return;
    _closed = true;
    _worker._streamSend(this, _StreamEnd(_id));
  }

  /// Drops the parse; nothing more comes.
  void cancel() {
    _closed = true;
    onChunk = null;
    onFailed = null;
    _worker._streamDone(this);
  }

  void _replied(ParsedChunk? chunk) {
    if (_finished) return;
    if (chunk == null) {
      _failed = true;
      _finished = true;
      onFailed?.call();
      return;
    }
    if (chunk.done) _finished = true;
    onChunk?.call(chunk);
  }
}

final class _StreamOpen {
  const _StreamOpen(
    this.id,
    this.decoder, {
    required this.sharedNames,
    required this.sharedLength,
  });

  final int id;
  final HtmlChunkDecoderFactory decoder;
  final List<String> sharedNames;
  final int sharedLength;
}

final class _StreamData {
  const _StreamData(this.id, this.bytes);

  final int id;
  final Uint8List bytes;
}

final class _StreamEnd {
  const _StreamEnd(this.id);

  final int id;
}

final class _StreamCancel {
  const _StreamCancel(this.id);

  final int id;
}

final class _StreamReply {
  const _StreamReply(this.id, this.chunk);

  final int id;

  /// `null` when the parse failed.
  final ParsedChunk? chunk;
}

final class _ParseRequest {
  const _ParseRequest({
    required this.id,
    required this.html,
    required this.bytes,
    required this.decode,
    required this.sharedNames,
    required this.sharedLength,
  });

  final int id;
  final String? html;
  final Uint8List? bytes;
  final HtmlDecoder? decode;

  /// Names added to the shared table since the last request.
  final List<String> sharedNames;

  /// The length of the shared table once they are added.
  final int sharedLength;
}

final class _ParseResponse {
  const _ParseResponse(this.id, this.parsed);

  final int id;
  final ParsedHtml? parsed;
}

void _workerMain(SendPort replies) {
  final requests = ReceivePort('html parse requests');
  replies.send(requests.sendPort);
  var inStep = true;
  final streams = <int, HtmlStreamParse>{};
  void catchUp(List<String> names, int length) {
    final shared = AtomTable.shared;
    names.forEach(shared.intern);
    inStep = inStep && shared.length == length;
  }

  void reply(int id, ParsedChunk? Function(HtmlStreamParse parse) step) {
    final parse = streams[id];
    if (parse == null) return;
    try {
      final chunk = step(parse);
      if (chunk == null) return;
      if (chunk.done) streams.remove(id);
      replies.send(_StreamReply(id, chunk));
    } on Object {
      streams.remove(id);
      replies.send(_StreamReply(id, null));
    }
  }

  requests.listen((message) {
    switch (message) {
      case _ParseRequest():
        catchUp(message.sharedNames, message.sharedLength);
        replies.send(
          _ParseResponse(message.id, _parseOrNull(message, inStep)),
        );
      case _StreamOpen(:final id, :final decoder):
        catchUp(message.sharedNames, message.sharedLength);
        if (!inStep) {
          replies.send(_StreamReply(id, null));
          return;
        }
        try {
          streams[id] = HtmlStreamParse(decoder());
        } on Object {
          replies.send(_StreamReply(id, null));
        }
      case _StreamData(:final id, :final bytes):
        reply(id, (parse) => parse.add(bytes));
      case _StreamEnd(:final id):
        reply(id, (parse) => parse.close());
      case _StreamCancel(:final id):
        streams.remove(id);
    }
  });
}

/// The parse, or `null` when the worker's atoms are out of step or the
/// decoder failed, so the caller parses the page itself.
ParsedHtml? _parseOrNull(_ParseRequest request, bool inStep) {
  if (!inStep) return null;
  try {
    return _parse(request);
  } on Object {
    return null;
  }
}

ParsedHtml? _parse(_ParseRequest request) {
  final text = switch ((request.html, request.bytes, request.decode)) {
    (final String html, _, _) => html,
    (null, final Uint8List bytes, final HtmlDecoder decode) => decode(bytes),
    _ => null,
  };
  if (text == null) return null;
  final base = AtomTable.shared.length;
  final atoms = AtomTable.fromShared();
  final arena = DocumentArena(atoms, capacity: _capacityFor(text.length));
  final result = HtmlParser(arena).parse(StringSourceText(text));
  return ParsedHtml(
    text: text,
    lanes: arena.exportLanes(),
    root: result.root,
    bufferId: result.bufferId,
    styleNodes: Int32List.fromList(result.styleNodes),
    scriptNodes: Int32List.fromList(result.scriptNodes),
    linkNodes: Int32List.fromList(result.linkNodes),
    quirksMode: result.quirksMode,
    hasDeclarativeShadow: _hasDeclarativeShadow(arena),
    atomBase: base,
    newAtoms: atoms.namesFrom(base),
  );
}

/// Room for the nodes a page of [length] code units usually has, so the
/// lanes grow once or twice instead of ten times.
int _capacityFor(int length) {
  var capacity = 1024;
  while (capacity * 32 < length) {
    capacity *= 2;
  }
  return capacity;
}

bool _hasDeclarativeShadow(DocumentArena arena) {
  final mode = arena.atoms.lookup('shadowrootmode');
  if (mode < 0) return false;
  for (var node = 0; node < arena.length; node++) {
    if (arena.tagAtom[node] == Atoms.template &&
        arena.hasAttribute(node, mode)) {
      return true;
    }
  }
  return false;
}
