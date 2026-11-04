import 'dart:typed_data';

/// A connection a host opened for a script's `WebSocket`.
abstract interface class HostSocket {
  /// The sub-protocol the server chose, or an empty string.
  String get protocol;

  /// Starts delivering what the server sends. Text arrives as a `String`
  /// and binary frames as a [Uint8List].
  void listen({
    required void Function(Object data) onMessage,
    required void Function(int? code, String? reason) onClose,
    required void Function() onError,
  });

  void send(Object data);

  void close([int? code, String? reason]);
}

/// Opens a [HostSocket] to [url], or throws.
typedef HostSocketConnector =
    Future<HostSocket> Function(String url, List<String> protocols);

/// The host's cookie jar as `document.cookie` reaches it.
abstract interface class HostCookies {
  /// The page's `document.cookie` value, or `null` when the host keeps no
  /// cookies for it and the page keeps its own.
  String? read();

  /// Hands an assignment to `document.cookie` to the host; returns whether
  /// it took it, so the page keeps the cookie itself otherwise.
  bool write(String cookie);
}

/// The host's clipboard as `navigator.clipboard` reaches it. The engine
/// decides when a page may ask; the host decides what to put there and what
/// to give back.
abstract interface class ClipboardAccess {
  /// Puts [text] on the clipboard. Called only after a user gesture.
  Future<void> writeText(String text);

  /// The text on the clipboard, or `null` when the page may not read it.
  /// [userGesture] says whether the call came within a user's click or key
  /// press, which a host that has no permission prompt can use as the grant.
  Future<String?> readText({required bool userGesture});
}

/// What a host lends a page's optional web APIs: its sockets, cookies and
/// clipboard, and word that it left fullscreen. An extension reads these
/// when a page uses them, so a host may set them after the page started; an
/// API whose service is unset behaves as it does in a harness.
final class HostServices {
  HostServices({this.socketConnector, this.cookies, this.clipboard});

  /// Opens a script's `WebSocket`; without it a connection fails the way an
  /// unreachable server would.
  HostSocketConnector? socketConnector;

  /// The host's cookie jar; without it `document.cookie` holds only what
  /// the page wrote.
  HostCookies? cookies;

  /// The system clipboard; without it writes are taken and reads answer an
  /// empty string.
  ClipboardAccess? clipboard;

  final List<void Function()> _fullscreenLeft = [];

  /// Calls [listener] when the host leaves fullscreen on its own.
  void onFullscreenLeft(void Function() listener) =>
      _fullscreenLeft.add(listener);

  /// The host left fullscreen without the page asking, as it does on Esc.
  void fullscreenLeft() {
    for (final listener in _fullscreenLeft) {
      listener();
    }
  }
}
