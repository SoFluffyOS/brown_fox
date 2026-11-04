import 'dart:async';
import 'dart:io';

import 'package:lumide_html_preview/lumide_html_preview.dart';

/// A response whose status and headers have arrived and whose body has not
/// been read yet, so a host can decide what to do with it before a large
/// file fills memory: read it whole with [readAll], or stream [body] to disk
/// or into `PreviewSession.reloadStream`.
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

  /// The response [head] describes, read with [maxBytes] and [idleTimeout].
  RemoteStream.of(
    RemoteHead head, {
    this.maxBytes = 16 * 1024 * 1024,
    this.idleTimeout = const Duration(seconds: 10),
  }) : status = head.status,
       statusText = head.statusText,
       url = head.url,
       headers = head.headers,
       setCookies = head.setCookies,
       body = head.body,
       encoding = head.encoding;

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
    final bytes = await readRemoteBody(
      body,
      encoding: encoding,
      maxBytes: maxBytes,
      idleTimeout: idleTimeout,
    );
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

/// An [HttpRemoteFetcher] that can also hand a response over before its
/// body is read.
final class StreamingHttpFetcher implements StreamingRemoteFetcher {
  StreamingHttpFetcher([HttpRemoteFetcher? http])
    : http = http ?? HttpRemoteFetcher();

  /// What sends the requests.
  final HttpRemoteFetcher http;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) => http.fetch(url, method: method, body: body, headers: headers);

  @override
  Future<RemoteStream?> open(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final head = await http.send(
      url,
      method: method,
      body: body,
      headers: headers,
    );
    if (head == null) return null;
    return RemoteStream.of(
      head,
      maxBytes: http.maxBytes,
      idleTimeout: http.timeout,
    );
  }

  /// Closes the connections.
  void close() => http.close();
}
