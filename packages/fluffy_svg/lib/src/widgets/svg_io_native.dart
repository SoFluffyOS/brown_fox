import 'dart:io';
import 'dart:typed_data';

/// The bytes of the file at [path].
Future<Uint8List> readSvgFile(String path) => File(path).readAsBytes();

/// The body of [url], fetched with [headers]; an error for a status other
/// than 2xx.
Future<Uint8List> fetchSvg(String url, Map<String, String> headers) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.getUrl(Uri.parse(url));
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(
      const Duration(seconds: 30),
    );
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    }
    final builder = BytesBuilder(copy: false);
    await response.timeout(const Duration(seconds: 30)).forEach(builder.add);
    return builder.takeBytes();
  } finally {
    client.close();
  }
}

/// [bytes] unpacked from gzip, as an `.svgz` is.
Uint8List gunzipSvg(Uint8List bytes) {
  try {
    return Uint8List.fromList(gzip.decode(bytes));
  } on FormatException {
    return bytes;
  }
}
