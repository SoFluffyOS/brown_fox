import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/content_encoding.dart';
import 'package:lumide_html_preview/src/session/remote_body.dart';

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
final class HttpRemoteFetcher implements RemoteFetcher {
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
    final head = await send(
      url,
      method: method,
      body: body,
      headers: headers,
    );
    if (head == null) return null;
    final bytes = await readRemoteBody(
      head.body,
      encoding: head.encoding,
      maxBytes: maxBytes,
      idleTimeout: timeout,
    );
    if (bytes == null) return null;
    return RemoteResponse(
      status: head.status,
      bytes: bytes,
      url: head.url,
      headers: Map.of(head.headers)..remove(HttpHeaders.contentEncodingHeader),
      statusText: head.statusText,
      setCookies: head.setCookies,
    );
  }

  /// Sends the request and returns once the status and headers are in,
  /// before the body is read, or `null` when it failed. Listen to the body
  /// once.
  Future<RemoteHead?> send(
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
      return (
        status: response.statusCode,
        statusText: response.reasonPhrase,
        url: finalUrl.toString(),
        headers: received,
        setCookies: response.headers[HttpHeaders.setCookieHeader] ?? const [],
        body: response,
        encoding: encoding,
      );
    } on Exception {
      return null;
    }
  }

  void close() => _client?.close(force: true);
}
