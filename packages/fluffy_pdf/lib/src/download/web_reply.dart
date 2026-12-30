import 'dart:typed_data';

/// The answer of a server.
final class WebReply {
  const WebReply({
    required this.status,
    required this.header,
    required this.isPlain,
    required this.body,
  });

  final int status;
  final String? Function(String name) header;

  /// Whether the bytes come as they are, rather than compressed on the way.
  final bool isPlain;

  /// Whoever stops listening ends the transfer.
  final Stream<Uint8List> body;
}
