import 'dart:js_interop';
import 'dart:typed_data';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url, JSAny? init);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

/// Files cannot be read in a browser.
Future<Uint8List> readSvgFile(String path) => Future.error(
  UnsupportedError('SVG files cannot be read in a browser'),
);

/// The body of [url], fetched by the browser with [headers]; an error for a
/// status other than 2xx.
Future<Uint8List> fetchSvg(String url, Map<String, String> headers) async {
  final init = {'headers': headers}.jsify();
  final response = await _fetch(
    url.toJS,
    init,
  ).toDart.timeout(const Duration(seconds: 30));
  if (!response.ok) {
    throw StateError('HTTP ${response.status} for $url');
  }
  final body = await response.arrayBuffer().toDart.timeout(
    const Duration(seconds: 30),
  );
  return body.toDart.asUint8List();
}

/// The browser unpacks a gzipped response itself.
Uint8List gunzipSvg(Uint8List bytes) => bytes;
