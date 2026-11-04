@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String redSquare =
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">'
    '<rect width="24" height="24" fill="#ff0000"/></svg>';

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSString> parts, JSAny options);
}

@JS('URL.createObjectURL')
external JSString _createObjectUrl(_Blob blob);

void main() {
  test('a picture at a URL is fetched by the browser', () async {
    final url = _createObjectUrl(
      _Blob([redSquare.toJS].toJS, {'type': 'image/svg+xml'}.jsify()!),
    ).toDart;
    final text = await SvgNetworkLoader(url).load(rootBundle);
    expect(text, redSquare);
  });

  test('a URL that cannot be fetched fails the load', () async {
    final loading = const SvgNetworkLoader(
      'blob:null/missing',
    ).load(rootBundle);
    await expectLater(loading, throwsA(anything));
  });
}
