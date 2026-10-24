import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/content_encoding.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';

/// A response whose status and headers have arrived and whose body has not
/// been read yet, so a host can decide what to do with it before a large
/// file fills memory: read it whole with [readAll], or stream [body] to disk.
final class RemoteStream {
  RemoteStream({
    required this.status,
    required this.url,
    required this.body,
    this.statusText = '',
    this.headers = const {},
    this.setCookies = const [],
    this.encoding,
    this.maxBytes = 16 * 1024 * 1024,
    this.idleTimeout = const Duration(seconds: 10),
  });

  final int status;
  final String statusText;

  /// The final address, after redirects.
  final String url;

  /// Response headers by lowercase name, values joined with `, `.
  final Map<String, String> headers;
  final List<String> setCookies;

  /// The body as it came off the wire, apart from a lone gzip that the
  /// client already unpacked. Listen once.
  final Stream<List<int>> body;

  /// The `Content-Encoding` [body] still carries, if any.
  final String? encoding;
  final int maxBytes;
  final Duration idleTimeout;

  /// The whole body, unpacked, as a [RemoteResponse]; `null` when it is too
  /// large, stalls or cannot be unpacked. Do not also listen to [body].
  Future<RemoteResponse?> readAll() async {
    final builder = BytesBuilder(copy: false);
    final finished = Completer<bool>();
    var total = 0;
    Timer? idle;
    late final StreamSubscription<List<int>> subscription;
    void giveUp() {
      if (finished.isCompleted) return;
      finished.complete(false);
      unawaited(subscription.cancel());
    }

    // The timer restarts with every chunk, so only a stall ends the read.
    void restart() {
      idle?.cancel();
      idle = Timer(idleTimeout, giveUp);
    }

    restart();
    subscription = body.listen(
      (chunk) {
        total += chunk.length;
        if (total > maxBytes) {
          giveUp();
          return;
        }
        builder.add(chunk);
        restart();
      },
      onDone: () {
        if (!finished.isCompleted) finished.complete(true);
      },
      onError: (Object _) => giveUp(),
      cancelOnError: true,
    );
    final complete = await finished.future;
    idle?.cancel();
    if (!complete) return null;
    final bytes = decodeContentEncoding(builder.takeBytes(), encoding);
    if (bytes == null) return null;
    final received = Map<String, String>.of(headers)
      ..remove(HttpHeaders.contentEncodingHeader);
    return RemoteResponse(
      status: status,
      bytes: bytes,
      url: url,
      headers: received,
      statusText: statusText,
      setCookies: setCookies,
    );
  }
}

/// A [RemoteFetcher] that can also hand over a response before reading its
/// body.
abstract interface class StreamingRemoteFetcher implements RemoteFetcher {
  /// Sends the request and returns once the headers are in, or `null` when it
  /// failed.
  Future<RemoteStream?> open(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  });
}
