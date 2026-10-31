import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/fetch_slots.dart';
import 'package:lumide_html_preview/src/session/remote_fetcher.dart';
import 'package:lumide_html_preview/src/session/response_type_check.dart';

/// A page's remote files, fetched once each. Files that finish tell the
/// session, which applies them to the page without loading it again.
///
/// Pictures take turns through [maxPictureFetches] slots, in the order they
/// were asked for; stylesheets, scripts and fonts never wait behind them.
/// On a page of 2000 pictures 32 slots finished sooner than 12 or 64, and
/// its first frame came three times sooner than with every request at once.
///
/// The bytes of files that came in are kept for the page to read again, a
/// reload or a picture decoded once more, under [maxKeptBytes]: the least
/// recently read go first, and a file read after that is downloaded again.
/// Stylesheets stay while the page does, as every change to the sheets
/// reads them all again.
final class RemoteResources {
  RemoteResources({
    required this.fetcher,
    required this.onArrived,
    int maxPictureFetches = 32,
    this.maxKeptBytes = 16 * 1024 * 1024,
  }) : _pictureSlots = FetchSlots(maxPictureFetches);

  final RemoteFetcher fetcher;
  final FetchSlots _pictureSlots;

  /// Bytes of arrived files kept at most.
  final int maxKeptBytes;

  /// Called after a requested file arrived, or failed, with its address and
  /// what it was asked for.
  final void Function(String url, String destination) onArrived;

  final Map<String, Future<Uint8List?>> _inFlight = {};
  final Set<String> _asked = {};
  final Set<String> _settled = {};
  final Set<String> _failed = {};
  final LinkedHashMap<String, Uint8List> _kept = LinkedHashMap();
  final Set<String> _pinned = {};
  final Map<String, Uint8List> _seeds = {};

  /// Decoded text of the stylesheets, which stay as long as their bytes.
  final Map<String, String> _texts = {};
  var _keptBytes = 0;
  var _started = 0;
  var _finished = 0;
  var _generation = 0;
  var _disposed = false;

  /// Bytes of arrived files held now.
  int get keptBytes => _keptBytes;

  /// The bytes of [url] when they have arrived and are still kept, or
  /// `null`.
  Uint8List? bytesIfDone(String url) {
    final bytes = _kept.remove(url);
    if (bytes == null) return null;
    _kept[url] = bytes;
    return bytes;
  }

  /// The text of [url] when it has arrived and is still kept, or `null`.
  ///
  /// A stylesheet's text is decoded once: the page reads every sheet again
  /// each time a file arrives before its first paint, and on each change to
  /// its sheets.
  String? textIfDone(String url) {
    if (_texts[url] case final text?) return text;
    final bytes = bytesIfDone(url);
    if (bytes == null) return null;
    final text = utf8.decode(bytes, allowMalformed: true);
    if (_pinned.contains(url)) _texts[url] = text;
    return text;
  }

  /// Whether [url] has been answered, with a file or with a failure.
  bool isSettled(String url) => _settled.contains(url);

  /// Records [bytes] as the content of [url], for a file the host already
  /// downloaded, so the page does not fetch it a second time. The next page
  /// started with [beginPage] keeps it too.
  void seed(String url, Uint8List bytes) {
    if (_disposed) return;
    _seeds[url] = bytes;
    _settle(url, bytes);
  }

  /// Forgets what the previous page fetched, keeping the files seeded since,
  /// so a tab that visits many pages does not hold all of them. Requests
  /// still in flight for the old page land nowhere.
  void beginPage() {
    _generation++;
    _pictureSlots.cancelAll();
    _inFlight.clear();
    _asked.clear();
    _settled.clear();
    _failed.clear();
    _notJavaScript.clear();
    _kept.clear();
    _pinned.clear();
    _texts.clear();
    _keptBytes = 0;
    _started = 0;
    _finished = 0;
    _settledWithoutDownload = 0;
    _seeds.forEach(_settle);
    _seeds.clear();
  }

  /// How many downloads were started, and how many of those have finished.
  int get requestedCount => _started + _settledWithoutDownload;

  int get arrivedCount => _finished + _settledWithoutDownload;

  /// Files that were answered without a download of this page: seeds.
  var _settledWithoutDownload = 0;

  /// Files that arrived with a type that is not JavaScript: a classic
  /// script may use them, a module script may not.
  final Set<String> _notJavaScript = {};

  /// Whether [url] arrived with a type a module script may not use.
  bool isRefusedAsModule(String url) => _notJavaScript.contains(url);

  /// Whether [url] was asked for already.
  bool wasRequested(String url) => _asked.contains(url);

  /// Starts fetching [url] unless it is on its way, kept or failed;
  /// [onArrived] runs when it lands. [destination] says what the file is
  /// for: `style`, `script`, `image`, `font` or `empty`.
  void request(String url, {String destination = 'empty'}) {
    if (_disposed) return;
    final known =
        _inFlight.containsKey(url) ||
        _kept.containsKey(url) ||
        _failed.contains(url);
    if (known) return;
    fetch(url, destination: destination);
  }

  /// The bytes of [url], from what is kept or the network. [destination] is
  /// sent as `Sec-Fetch-Dest`, so the network layer can queue a stylesheet
  /// before a picture and apply the rules that fit each kind of file.
  ///
  /// A `module` destination is a script that is refused unless it was sent
  /// as JavaScript, as Chrome refuses a module script of any other type.
  Future<Uint8List?> fetch(String url, {String destination = 'empty'}) {
    if (destination != 'module') return _fetch(url, destination);
    return _fetch(url, 'script').then(
      (bytes) => switch (_notJavaScript.contains(url)) {
        true => null,
        false => bytes,
      },
    );
  }

  Future<Uint8List?> _fetch(String url, String destination) {
    final kept = bytesIfDone(url);
    if (kept != null) return Future.value(kept);
    if (_failed.contains(url)) return Future.value();
    final running = _inFlight[url];
    if (running != null) return running;
    final uri = Uri.tryParse(url);
    if (uri == null || _disposed) return Future.value();
    _asked.add(url);
    _started++;
    final generation = _generation;
    final download = _load(uri, url, destination, generation);
    _inFlight[url] = download;
    return download;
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
    if (response case final RemoteResponse ok when ok.isOk && isCurrent) {
      if (!ResponseTypeCheck.isJavaScript(ok.headers)) _notJavaScript.add(url);
    }
    if (destination == 'image' && isCurrent) _pictureSlots.release();
    final bytes = switch (response) {
      final RemoteResponse ok
          when ok.isOk && !ResponseTypeCheck.refuses(destination, ok.headers) =>
        ok.bytes,
      _ => null,
    };
    if (!isCurrent || _disposed) return bytes;
    _inFlight.remove(url)?.ignore();
    _finished++;
    if (destination == 'style') _pinned.add(url);
    switch (bytes) {
      case final Uint8List loaded:
        _keep(url, loaded);
      case null:
        _failed.add(url);
    }
    _settled.add(url);
    onArrived(url, destination);
    return bytes;
  }

  void _settle(String url, Uint8List bytes) {
    if (_settled.add(url)) _settledWithoutDownload++;
    _failed.remove(url);
    _keep(url, bytes);
  }

  void _keep(String url, Uint8List bytes) {
    _texts.remove(url);
    final previous = _kept.remove(url);
    if (previous != null) _keptBytes -= previous.length;
    _kept[url] = bytes;
    _keptBytes += bytes.length;
    if (_keptBytes <= maxKeptBytes) return;
    // The file that just came is dropped last: its reader has it already.
    final droppable = [
      for (final kept in _kept.keys)
        if (kept != url && !_pinned.contains(kept)) kept,
      if (!_pinned.contains(url)) url,
    ];
    for (final oldest in droppable) {
      if (_keptBytes <= maxKeptBytes) return;
      _keptBytes -= _kept.remove(oldest)?.length ?? 0;
    }
  }

  void dispose() {
    _disposed = true;
    _pictureSlots.cancelAll();
    _inFlight.clear();
    _kept.clear();
    _pinned.clear();
    _texts.clear();
    _keptBytes = 0;
  }
}
