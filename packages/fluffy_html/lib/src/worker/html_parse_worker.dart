import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';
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
    final shared = AtomTable.shared;
    final names = shared.namesFrom(_sharedSent);
    _sharedSent = shared.length;
    _requests.send(
      _ParseRequest(
        id: id,
        html: html,
        bytes: bytes,
        decode: decode,
        sharedNames: names,
        sharedLength: shared.length,
      ),
    );
    return completer.future;
  }

  void _answered(Object? message) {
    if (message is! _ParseResponse) return;
    _pending.remove(message.id)?.complete(message.parsed);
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
  }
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
  requests.listen((message) {
    if (message is! _ParseRequest) return;
    final shared = AtomTable.shared;
    message.sharedNames.forEach(shared.intern);
    inStep = inStep && shared.length == message.sharedLength;
    replies.send(_ParseResponse(message.id, _parseOrNull(message, inStep)));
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
