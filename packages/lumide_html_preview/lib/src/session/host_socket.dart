import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_net/fluffy_net.dart';

/// A script's `WebSocket` over `dart:io`.
final class IoHostSocket implements HostSocket {
  IoHostSocket._(this._socket);

  /// A script's socket over [socket], which the host connected already.
  factory IoHostSocket.over(WebSocket socket) => IoHostSocket._(socket);

  final WebSocket _socket;
  StreamSubscription<dynamic>? _subscription;

  /// Connects to [url], failing if the server does not accept the upgrade.
  static Future<IoHostSocket> connect(
    String url,
    List<String> protocols, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final socket = await WebSocket.connect(
      url,
      protocols: protocols,
    ).timeout(timeout);
    return IoHostSocket._(socket);
  }

  @override
  String get protocol => _socket.protocol ?? '';

  @override
  void listen({
    required void Function(Object data) onMessage,
    required void Function(int? code, String? reason) onClose,
    required void Function() onError,
  }) {
    _subscription = _socket.listen(
      (dynamic data) {
        switch (data) {
          case final String text:
            onMessage(text);
          case final List<int> bytes:
            onMessage(Uint8List.fromList(bytes));
        }
      },
      onError: (Object error) => onError(),
      onDone: () => onClose(_socket.closeCode, _socket.closeReason),
    );
  }

  @override
  void send(Object data) {
    switch (data) {
      case final String text:
        _socket.add(text);
      case final Uint8List bytes:
        _socket.add(bytes);
    }
  }

  @override
  void close([int? code, String? reason]) {
    unawaited(_subscription?.cancel());
    unawaited(_socket.close(code, reason));
  }
}
