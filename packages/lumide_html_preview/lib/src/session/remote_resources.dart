import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/content_encoding.dart';
import 'package:lumide_html_preview/src/session/fetch_slots.dart';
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

/// A page's remote files, fetched once each. Files that finish tell the
/// session, which applies them to the page without loading it again.
///
/// Pictures take turns through [maxPictureFetches] slots, in the order they
/// were asked for; stylesheets, scripts and fonts never wait behind them.
/// On a page of 2000 pictures 32 slots finished sooner than 12 or 64, and
/// its first frame came three times sooner than with every request at once.
final class RemoteResources {
  RemoteResources({
    required this.fetcher,
    required this.onArrived,
    int maxPictureFetches = 32,
  }) : _pictureSlots = FetchSlots(maxPictureFetches);

  final RemoteFetcher fetcher;
  final FetchSlots _pictureSlots;

  /// Called after a requested file arrived, or failed, with its address and
  /// what it was asked for.
  final void Function(String url, String destination) onArrived;

  final Map<String, Future<Uint8List?>> _requests = {};
  final Map<String, Uint8List?> _done = {};
  final Map<String, Uint8List> _seeds = {};
  var _generation = 0;
  var _disposed = false;

  /// The bytes of [url] when they have arrived, or `null`.
  Uint8List? bytesIfDone(String url) => _done[url];

  /// The text of [url] when it has arrived, or `null`.
  String? textIfDone(String url) {
    final bytes = _done[url];
    if (bytes == null) return null;
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Whether [url] has been answered, with a file or with a failure.
  bool isSettled(String url) => _done.containsKey(url);

  /// Records [bytes] as the content of [url], for a file the host already
  /// downloaded, so the page does not fetch it a second time. The next page
  /// started with [beginPage] keeps it too.
  void seed(String url, Uint8List bytes) {
    if (_disposed) return;
    _seeds[url] = bytes;
    _done[url] = bytes;
    _requests[url] = Future.value(bytes);
  }

  /// Forgets what the previous page fetched, keeping the files seeded since,
  /// so a tab that visits many pages does not hold all of them. Requests
  /// still in flight for the old page land nowhere.
  void beginPage() {
    _generation++;
    _pictureSlots.cancelAll();
    _requests.clear();
    _done.clear();
    _seeds.forEach((url, bytes) {
      _done[url] = bytes;
      _requests[url] = Future.value(bytes);
    });
    _seeds.clear();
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
    fetch(url, destination: destination);
  }

  /// The bytes of [url], from the cache or the network. [destination] is
  /// sent as `Sec-Fetch-Dest`, so the network layer can queue a stylesheet
  /// before a picture and apply the rules that fit each kind of file.
  Future<Uint8List?> fetch(String url, {String destination = 'empty'}) {
    final existing = _requests[url];
    if (existing != null) return existing;
    final uri = Uri.tryParse(url);
    if (uri == null || _disposed) return Future.value();
    return _requests[url] = _load(uri, url, destination, _generation);
  }

  /// Starts the download of [url] now, or for a picture once a slot is
  /// free, so a picture asked for first is also fetched first.
  Future<Uint8List?> _load(
    Uri uri,
    String url,
    String destination,
    int generation,
  ) {
    final isPicture = destination == 'image';
    if (!isPicture || _pictureSlots.tryAcquire()) {
      return _download(uri, url, destination, generation);
    }
    return _pictureSlots.whenFree().then(
      (granted) => switch (granted) {
        true => _download(uri, url, destination, generation),
        false => null,
      },
    );
  }

  Future<Uint8List?> _download(
    Uri uri,
    String url,
    String destination,
    int generation,
  ) async {
    RemoteResponse? response;
    try {
      response = await fetcher.fetch(
        uri,
        headers: {'Sec-Fetch-Dest': destination},
      );
    } on Exception {
      response = null;
    }
    final isCurrent = generation == _generation;
    if (destination == 'image' && isCurrent) _pictureSlots.release();
    final bytes = switch (response) {
      final RemoteResponse ok when ok.isOk => ok.bytes,
      _ => null,
    };
    if (!isCurrent || _disposed) return bytes;
    _done[url] = bytes;
    onArrived(url, destination);
    return bytes;
  }

  void dispose() {
    _disposed = true;
    _pictureSlots.cancelAll();
  }
}
