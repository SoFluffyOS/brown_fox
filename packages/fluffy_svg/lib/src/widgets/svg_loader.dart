import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/widgets/svg_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the text of an SVG comes from. [cacheKey] tells loaders of the same
/// picture apart from others, so a picture loaded once is shown again at
/// once.
abstract class SvgLoader {
  /// Creates a loader.
  const SvgLoader();

  /// Equal for loaders that load the same text.
  Object get cacheKey;

  /// The text when it is at hand without waiting, as for a string or bytes.
  String? get immediate => null;

  /// Loads the text; [bundle] is the asset bundle of the widget's context.
  Future<String> load(AssetBundle bundle);

  /// The bytes of a picture the document's `<image>` names by [href],
  /// resolved against where the document came from, for a widget that
  /// loads external pictures (`FluffySvg.externalImages`). This loader
  /// reads absolute `http`, `https` and `file` URLs; loaders that know
  /// their document's location also resolve relative ones against it.
  /// `null` when it cannot be had.
  Future<Uint8List?> fetchResource(String href, AssetBundle bundle) =>
      fetchAbsoluteResource(href, const {});
}

/// The bytes at the absolute URL [href] (`http`, `https` or `file`), or
/// `null` for a relative reference or another scheme.
Future<Uint8List?> fetchAbsoluteResource(
  String href,
  Map<String, String> headers,
) async {
  final uri = Uri.tryParse(href.trim());
  if (uri == null || !uri.hasScheme) return null;
  return switch (uri.scheme.toLowerCase()) {
    'http' || 'https' => fetchSvg(uri.toString(), headers),
    'file' => readSvgFile(uri.toFilePath()),
    _ => null,
  };
}

/// An SVG given as text.
final class SvgStringLoader extends SvgLoader {
  /// Loads SVG held in [source].
  const SvgStringLoader(this.source);

  /// The SVG text.
  final String source;

  @override
  String toString() => 'SvgStringLoader(${source.length} characters)';

  @override
  Object get cacheKey => source;

  @override
  String get immediate => source;

  @override
  Future<String> load(AssetBundle bundle) => SynchronousFuture(source);
}

/// An SVG given as its UTF-8 bytes.
final class SvgBytesLoader extends SvgLoader {
  /// Loads SVG held in [bytes] (UTF-8, or gzipped when the bytes say so).
  SvgBytesLoader(this.bytes);

  /// The bytes of the file.
  final Uint8List bytes;

  late final String _text = decodeSvgBytes(bytes);

  @override
  String toString() => 'SvgBytesLoader(${bytes.length} bytes)';

  @override
  Object get cacheKey => _text;

  @override
  String get immediate => _text;

  @override
  Future<String> load(AssetBundle bundle) => SynchronousFuture(_text);
}

/// An SVG in the app's assets.
final class SvgAssetLoader extends SvgLoader {
  /// Loads the asset [name] from [bundle] (the root bundle by default), of [package] when given.
  const SvgAssetLoader(this.name, {this.bundle, this.package});

  /// The asset's name.
  final String name;

  /// The bundle to read from instead of the widget's.
  final AssetBundle? bundle;

  /// The package the asset belongs to, as `Image.asset` takes it.
  final String? package;

  /// The key the asset is found under in the bundle.
  String get key => switch (package) {
    final owner? => 'packages/$owner/$name',
    null => name,
  };

  @override
  String toString() => 'SvgAssetLoader($key)';

  @override
  Object get cacheKey => ('asset', key, bundle);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await _bytes(this.bundle ?? bundle));

  Future<Uint8List> _bytes(AssetBundle from, [String? name]) async {
    final data = await from.load(name ?? key);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// A relative [href] names another asset beside this one.
  @override
  Future<Uint8List?> fetchResource(String href, AssetBundle bundle) async {
    final absolute = Uri.tryParse(href.trim());
    if (absolute == null || absolute.hasScheme) {
      return fetchAbsoluteResource(href, const {});
    }
    final name = Uri.parse(key).resolveUri(absolute).path;
    return _bytes(this.bundle ?? bundle, Uri.decodeComponent(name));
  }
}

/// An SVG file on disk, by its path. Not available on the web.
final class SvgFileLoader extends SvgLoader {
  /// Loads the file at [path]; not available in a browser.
  const SvgFileLoader(this.path);

  /// The file's path.
  final String path;

  @override
  String toString() => 'SvgFileLoader($path)';

  @override
  Object get cacheKey => ('file', path);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await readSvgFile(path));

  /// A relative [href] names a file beside this one.
  @override
  Future<Uint8List?> fetchResource(String href, AssetBundle bundle) {
    final absolute = Uri.tryParse(href.trim());
    if (absolute == null || absolute.hasScheme) {
      return fetchAbsoluteResource(href, const {});
    }
    final resolved = Uri.file(path).resolveUri(absolute);
    return readSvgFile(resolved.toFilePath());
  }
}

/// An SVG at an `http`, `https` or `data:` URL.
final class SvgNetworkLoader extends SvgLoader {
  /// Loads [url], sending [headers] with the request; a `data:` URL is decoded in place.
  const SvgNetworkLoader(this.url, {this.headers});

  /// The address of the picture.
  final String url;

  /// Headers sent with the request.
  final Map<String, String>? headers;

  @override
  String toString() => 'SvgNetworkLoader($url)';

  @override
  Object get cacheKey => ('url', url);

  @override
  String? get immediate => switch (url.startsWith('data:')) {
    true => decodeSvgDataUri(url),
    false => null,
  };

  @override
  Future<String> load(AssetBundle bundle) async {
    if (immediate case final text?) return text;
    return decodeSvgBytes(await fetchSvg(url, headers ?? const {}));
  }

  /// A relative [href] is resolved against [url]; [headers] go with every
  /// request.
  @override
  Future<Uint8List?> fetchResource(String href, AssetBundle bundle) {
    final base = Uri.tryParse(url);
    final reference = Uri.tryParse(href.trim());
    if (base == null || reference == null) return Future.value();
    final resolved = switch (base.scheme.toLowerCase()) {
      'http' || 'https' => base.resolveUri(reference),
      _ => reference,
    };
    return fetchAbsoluteResource(resolved.toString(), headers ?? const {});
  }
}

/// The SVG text a `data:` URL holds, base64 or percent-encoded, or `null`
/// when it is not one.
String? decodeSvgDataUri(String url) => switch (parseDataUri(url)) {
  final data? => decodeSvgBytes(data.bytes),
  null => null,
};
