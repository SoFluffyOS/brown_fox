import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_net/src/event_source_api.dart';
import 'package:fluffy_net/src/page_cookies.dart';
import 'package:fluffy_net/src/websocket_api.dart';

/// `WebSocket`, `EventSource` and the cookies behind `document.cookie`.
/// The host reaches the socket connector through [WebSocketApi] and the
/// cookie jar through [PageCookies], both found with
/// `ScriptRuntime.extension`.
final class NetExtension implements ScriptExtension {
  const NetExtension();

  @override
  void install(ScriptRealm realm) {
    final ctx = realm.ctx;
    realm.eventTargets.defineEventClass('CloseEvent', const {
      'wasClean': false,
      'code': 0,
      'reason': '',
    });
    final cookies = PageCookies();
    ctx.cookies = cookies;
    final sockets = WebSocketApi(
      ctx,
      realm.window,
      realm.eventTargets,
      realm.network.data,
    )..install();
    EventSourceApi(ctx, realm.eventTargets, realm.network.fetch).install();
    realm
      ..provide(sockets)
      ..provide(cookies)
      ..blockPageCacheWhile(() => sockets.hasOpenSocket);
  }
}
