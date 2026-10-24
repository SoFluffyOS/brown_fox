import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/content_encoding.dart';
import 'package:lumide_html_preview/src/session/remote_stream.dart';

/// What a network request came back with.
final class RemoteResponse {
  const RemoteResponse({
    required this.status,
    required this.bytes,
    required this.url,
    this.headers = const {},
    this.statusText = '',
    this.setCookies = const [],
  });

  final int status;
  final Uint8List bytes;

  /// Response headers by lowercase name, values joined with `, `.
  final Map<String, String> headers;
  final String statusText;

  /// Each `Set-Cookie` header on its own: they cannot be joined into
  /// [headers] because a date inside one holds a comma.
  final List<String> setCookies;

  /// The final address, after redirects.
  final String url;

  bool get isOk => status >= 200 && status < 300;
}

/// Fetches resources a page names by address. A host supplies one to let
/// the preview reach CDNs; tests supply a fake.
abstract interface class RemoteFetcher {
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  });
}

/// A [RemoteFetcher] over `dart:io`: a short timeout, a size cap, and a
/// browser-like user agent because some CDNs refuse the default one.
///
/// With [followRedirects] off a redirect comes back as the response, for a
/// caller that must see each hop, such as one that keeps cookies.
final class HttpRemoteFetcher implements StreamingRemoteFetcher {
  HttpRemoteFetcher({
    this.timeout = const Duration(seconds: 10),
    this.maxBytes = 16 * 1024 * 1024,
    this.followRedirects = true,
  });

  final Duration timeout;
  final int maxBytes;
  final bool followRedirects;
  HttpClient? _client;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final stream = await open(
      url,
      method: method,
      body: body,
      headers: headers,
    );
    return stream?.readAll();
  }

  @override
  Future<RemoteStream?> open(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    if (url.scheme != 'http' && url.scheme != 'https') return null;
    final client = _client ??= HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 5);
    try {
      final request = await client.openUrl(method, url).timeout(timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
      );
      request.followRedirects = followRedirects;
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      request.headers.set(HttpHeaders.acceptEncodingHeader, acceptedEncodings);
      headers.forEach(request.headers.set);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close().timeout(timeout);
      final received = <String, String>{};
      response.headers.forEach((name, values) {
        received[name.toLowerCase()] = values.join(', ');
      });
      // The client unpacks a lone gzip itself; br and deflate are left to us.
      final alreadyUnpacked =
          response.compressionState ==
          HttpClientResponseCompressionState.decompressed;
      final encoding = switch (alreadyUnpacked) {
        true => null,
        false => received[HttpHeaders.contentEncodingHeader],
      };
      if (alreadyUnpacked) received.remove(HttpHeaders.contentEncodingHeader);
      final finalUrl = switch (response.redirects.isEmpty) {
        true => url,
        false => url.resolveUri(response.redirects.last.location),
      };
      return RemoteStream(
        status: response.statusCode,
        statusText: response.reasonPhrase,
        url: finalUrl.toString(),
        headers: received,
        setCookies: response.headers[HttpHeaders.setCookieHeader] ?? const [],
        body: response,
        encoding: encoding,
        maxBytes: maxBytes,
        idleTimeout: timeout,
      );
    } on Exception {
      return null;
    }
  }

  void close() => _client?.close(force: true);
}

/// A page's remote files, fetched once each. Requests that finish tell the
/// session, which loads the page again with what has arrived.
final class RemoteResources {
  RemoteResources({required this.fetcher, required this.onArrived});

  final RemoteFetcher fetcher;

  /// Called after a requested file arrived, or failed.
  final void Function() onArrived;

  final Map<String, Future<Uint8List?>> _requests = {};
  final Map<String, Uint8List?> _done = {};
  var _disposed = false;

  /// The bytes of [url] when they have arrived, or `null`.
  Uint8List? bytesIfDone(String url) => _done[url];

  /// The text of [url] when it has arrived, or `null`.
  String? textIfDone(String url) {
    final bytes = _done[url];
    if (bytes == null) return null;
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Records [bytes] as the content of [url], for a file the host already
  /// downloaded, so the page does not fetch it a second time.
  void seed(String url, Uint8List bytes) {
    if (_disposed) return;
    _done[url] = bytes;
    _requests[url] = Future.value(bytes);
  }

  /// How many files were asked for, and how many of those have come in.
  int get requestedCount => _requests.length;

  int get arrivedCount => _done.length;

  /// Whether [url] was asked for already.
  bool wasRequested(String url) => _requests.containsKey(url);

  /// Starts fetching [url] if nobody has; [onArrived] runs when it lands.
  /// [destination] says what the file is for: `style`, `script`, `image`,
  /// `font` or `empty`.
  void request(String url, {String destination = 'empty'}) {
    if (_disposed || _requests.containsKey(url)) return;
    unawaited(fetch(url, destination: destination).then((_) => onArrived()));
  }

  /// The bytes of [url], from the cache or the network. [destination] is
  /// sent as `Sec-Fetch-Dest`, so the network layer can queue a stylesheet
  /// before a picture and apply the rules that fit each kind of file.
  Future<Uint8List?> fetch(String url, {String destination = 'empty'}) {
    final existing = _requests[url];
    if (existing != null) return existing;
    final uri = Uri.tryParse(url);
    if (uri == null || _disposed) return Future.value();
    final future = fetcher
        .fetch(uri, headers: {'Sec-Fetch-Dest': destination})
        .then((response) {
          final bytes = switch (response) {
            final RemoteResponse ok when ok.isOk => ok.bytes,
            _ => null,
          };
          _done[url] = bytes;
          return bytes;
        });
    return _requests[url] = future;
  }

  void dispose() => _disposed = true;
}
