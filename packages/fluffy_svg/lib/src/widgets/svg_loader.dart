import 'dart:convert';

import 'package:fluffy_svg/src/widgets/svg_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the text of an SVG comes from. [cacheKey] tells loaders of the same
/// picture apart from others, so a picture loaded once is shown again at
/// once.
abstract class SvgLoader {
  const SvgLoader();

  /// Equal for loaders that load the same text.
  Object get cacheKey;

  /// The text when it is at hand without waiting, as for a string or bytes.
  String? get immediate => null;

  /// Loads the text; [bundle] is the asset bundle of the widget's context.
  Future<String> load(AssetBundle bundle);
}

/// An SVG given as text.
final class SvgStringLoader extends SvgLoader {
  const SvgStringLoader(this.source);

  final String source;

  @override
  Object get cacheKey => source;

  @override
  String get immediate => source;

  @override
  Future<String> load(AssetBundle bundle) => SynchronousFuture(source);
}

/// An SVG given as its UTF-8 bytes.
final class SvgBytesLoader extends SvgLoader {
  SvgBytesLoader(this.bytes);

  final Uint8List bytes;

  late final String _text = decodeSvgBytes(bytes);

  @override
  Object get cacheKey => _text;

  @override
  String get immediate => _text;

  @override
  Future<String> load(AssetBundle bundle) => SynchronousFuture(_text);
}

/// An SVG in the app's assets.
final class SvgAssetLoader extends SvgLoader {
  const SvgAssetLoader(this.name, {this.bundle, this.package});

  final String name;

  /// The bundle to read from instead of the widget's.
  final AssetBundle? bundle;

  /// The package the asset belongs to, as `Image.asset` takes it.
  final String? package;

  String get key => switch (package) {
    final owner? => 'packages/$owner/$name',
    null => name,
  };

  @override
  Object get cacheKey => ('asset', key, bundle);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await _bytes(this.bundle ?? bundle));

  Future<Uint8List> _bytes(AssetBundle from) async {
    final data = await from.load(key);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// An SVG file on disk, by its path. Not available on the web.
final class SvgFileLoader extends SvgLoader {
  const SvgFileLoader(this.path);

  final String path;

  @override
  Object get cacheKey => ('file', path);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await readSvgFile(path));
}

/// An SVG at an `http`, `https` or `data:` URL.
final class SvgNetworkLoader extends SvgLoader {
  const SvgNetworkLoader(this.url, {this.headers});

  final String url;
  final Map<String, String>? headers;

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
}

/// The text of SVG [bytes]: UTF-8, a byte order mark dropped, gzip (an
/// `.svgz`) unpacked.
String decodeSvgBytes(Uint8List bytes) {
  final unpacked = switch (bytes.length > 2 &&
      bytes[0] == 0x1F &&
      bytes[1] == 0x8B) {
    true => gunzipSvg(bytes),
    false => bytes,
  };
  final text = utf8.decode(unpacked, allowMalformed: true);
  return switch (text.startsWith('﻿')) {
    true => text.substring(1),
    false => text,
  };
}

/// The SVG text a `data:` URL holds, base64 or percent-encoded, or `null`
/// when it is not one.
String? decodeSvgDataUri(String url) {
  final data = _strict(url.trim()) ?? _lenient(url.trim());
  if (data == null) return null;
  return decodeSvgBytes(data.contentAsBytes());
}

UriData? _strict(String url) {
  try {
    return UriData.parse(url);
  } on FormatException {
    return null;
  }
}

/// Badge and icon URLs often hold raw `<` and `#`, which `UriData` refuses.
UriData? _lenient(String url) {
  final comma = url.indexOf(',');
  if (!url.startsWith('data:') || comma < 0) return null;
  final header = url.substring(5, comma);
  final body = url.substring(comma + 1);
  if (header.endsWith(';base64')) {
    try {
      return UriData.fromBytes(
        base64.decode(body.replaceAll(RegExp(r'\s'), '')),
      );
    } on FormatException {
      return null;
    }
  }
  final String text;
  try {
    text = Uri.decodeFull(body);
  } on ArgumentError {
    return UriData.fromString(body, mimeType: 'image/svg+xml', encoding: utf8);
  }
  return UriData.fromString(text, mimeType: 'image/svg+xml', encoding: utf8);
}
