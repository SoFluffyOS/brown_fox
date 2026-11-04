/// Optional network APIs for fluffy pages: `WebSocket`, `EventSource` and
/// the cookies behind `document.cookie`. Add [NetExtension] to a
/// `ScriptRuntime`'s extensions; without it they are absent.
library;

export 'package:fluffy_net/src/event_source_api.dart' show EventSourceApi;
export 'package:fluffy_net/src/net_extension.dart';
export 'package:fluffy_net/src/page_cookies.dart';
export 'package:fluffy_net/src/websocket_api.dart'
    show HostSocket, JsWebSocket, SocketConnector, WebSocketApi;
