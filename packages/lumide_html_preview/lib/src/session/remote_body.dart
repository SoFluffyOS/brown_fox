import 'dart:async';
import 'dart:typed_data';

import 'package:lumide_html_preview/src/session/content_encoding.dart';

/// A response whose status and headers arrived and whose [body] has not
/// been read yet. [headers] are by lowercase name, values joined with `, `;
/// [encoding] is the `Content-Encoding` the body still carries, apart from a
/// lone gzip the client already unpacked; [url] is the final address, after
/// redirects.
typedef RemoteHead = ({
  int status,
  String statusText,
  String url,
  Map<String, String> headers,
  List<String> setCookies,
  Stream<List<int>> body,
  String? encoding,
});

/// Reads [body] whole and unpacks its [encoding]; `null` when it is larger
/// than [maxBytes], stalls for [idleTimeout] or cannot be unpacked.
Future<Uint8List?> readRemoteBody(
  Stream<List<int>> body, {
  required int maxBytes,
  required Duration idleTimeout,
  String? encoding,
}) async {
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
  return decodeContentEncoding(builder.takeBytes(), encoding);
}
