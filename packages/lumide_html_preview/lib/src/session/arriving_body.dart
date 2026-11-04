import 'dart:async';
import 'dart:typed_data';

/// The body of a page as it downloads, kept until it is all here.
final class ArrivingBody {
  final BytesBuilder _received = BytesBuilder(copy: false);
  StreamSubscription<List<int>>? _subscription;

  /// Takes [body] in; [onEnded] runs once it ended or failed, with what
  /// arrived kept for [takeBytes].
  void listen(Stream<List<int>> body, {required void Function() onEnded}) {
    _subscription = body.listen(
      _received.add,
      onDone: onEnded,
      onError: (Object _) => onEnded(),
      cancelOnError: true,
    );
  }

  /// What arrived, handed over once.
  Uint8List takeBytes() => _received.takeBytes();

  /// Stops the download; nothing more arrives.
  void cancel() {
    unawaited(_subscription?.cancel());
    _received.clear();
  }
}
