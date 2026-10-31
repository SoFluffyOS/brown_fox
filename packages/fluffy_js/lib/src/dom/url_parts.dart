/// The pieces of a URL as the web platform spells them, shared by `URL`,
/// `location` and the address properties of `<a>` and `<area>`.
abstract final class UrlParts {
  static const _special = {'http', 'https', 'ws', 'wss', 'ftp', 'file'};

  /// Whether [uri] is one of the schemes whose empty path means `/`.
  static bool isSpecial(Uri uri) => _special.contains(uri.scheme);

  static String protocol(Uri uri) => switch (uri.scheme.isEmpty) {
    true => ':',
    false => '${uri.scheme}:',
  };

  static String host(Uri uri) => switch (uri.hasPort) {
    true => '${uri.host}:${uri.port}',
    false => uri.host,
  };

  static String port(Uri uri) => switch (uri.hasPort) {
    true => '${uri.port}',
    false => '',
  };

  static String origin(Uri uri) {
    if (uri.scheme == 'blob') {
      final inner = Uri.tryParse(uri.path);
      if (inner == null || !const {'http', 'https'}.contains(inner.scheme)) {
        return 'null';
      }
      return origin(inner);
    }
    if (!isSpecial(uri) || uri.scheme == 'file' || uri.host.isEmpty) {
      return 'null';
    }
    return '${uri.scheme}://${host(uri)}';
  }

  static String pathname(Uri uri) {
    if (uri.path.isEmpty && isSpecial(uri)) return '/';
    return uri.path;
  }

  static String search(Uri uri) =>
      switch (uri.hasQuery && uri.query.isNotEmpty) {
        true => '?${uri.query}',
        false => '',
      };

  static String hash(Uri uri) =>
      switch (uri.hasFragment && uri.fragment.isNotEmpty) {
        true => '#${uri.fragment}',
        false => '',
      };

  static String username(Uri uri) => uri.userInfo.split(':').first;

  static String password(Uri uri) {
    final parts = uri.userInfo.split(':');
    if (parts.length < 2) return '';
    return parts.skip(1).join(':');
  }

  /// The serialization browsers give: an empty path of a special URL is `/`.
  static String href(Uri uri) {
    if (isSpecial(uri) && uri.hasAuthority && uri.path.isEmpty) {
      return uri.replace(path: '/').toString();
    }
    return uri.toString();
  }

  /// [raw] resolved against [base], or [raw] itself when it cannot be.
  static String resolve(String base, String raw) {
    final target = Uri.tryParse(raw);
    if (target == null) return raw;
    if (target.hasScheme) {
      if (!isSpecial(target)) return raw;
      return href(target);
    }
    final baseUri = _parsedBase(base);
    if (baseUri == null || !baseUri.hasScheme || baseUri.scheme == 'about') {
      return raw;
    }
    if (baseUri.scheme == 'data' || baseUri.scheme == 'blob') return raw;
    return href(baseUri.resolveUri(target));
  }

  static String? _lastBase;
  static Uri? _lastBaseUri;

  /// [base] parsed, kept for the next call: a page resolves every link
  /// against the same base.
  static Uri? _parsedBase(String base) {
    if (identical(base, _lastBase) || base == _lastBase) return _lastBaseUri;
    final parsed = Uri.tryParse(base);
    _lastBase = base;
    _lastBaseUri = parsed;
    return parsed;
  }

  /// [uri] with one part replaced, or `null` when the value is unusable.
  static Uri? withPart(Uri uri, String part, String value) {
    try {
      switch (part) {
        case 'protocol':
          final scheme = value.replaceAll(RegExp(r':.*$'), '');
          if (scheme.isEmpty) return null;
          return uri.replace(scheme: scheme);
        case 'host':
          final colon = value.lastIndexOf(':');
          if (colon < 0) return uri.replace(host: value);
          final number = int.tryParse(value.substring(colon + 1));
          return uri.replace(host: value.substring(0, colon), port: number);
        case 'hostname':
          return uri.replace(host: value);
        case 'port':
          final number = int.tryParse(value);
          if (value.isNotEmpty && number == null) return null;
          return Uri(
            scheme: uri.scheme,
            userInfo: uri.userInfo,
            host: uri.host,
            port: number,
            path: uri.path,
            query: switch (uri.hasQuery) {
              true => uri.query,
              false => null,
            },
            fragment: switch (uri.hasFragment) {
              true => uri.fragment,
              false => null,
            },
          );
        case 'pathname':
          return uri.replace(
            path: switch (value.startsWith('/')) {
              true => value,
              false => '/$value',
            },
          );
        case 'search':
          final query = switch (value.startsWith('?')) {
            true => value.substring(1),
            false => value,
          };
          return Uri(
            scheme: uri.scheme,
            userInfo: uri.userInfo,
            host: uri.hasAuthority ? uri.host : null,
            port: uri.hasPort ? uri.port : null,
            path: uri.path,
            query: switch (query.isEmpty) {
              true => null,
              false => query,
            },
            fragment: switch (uri.hasFragment) {
              true => uri.fragment,
              false => null,
            },
          );
        case 'hash':
          final fragment = switch (value.startsWith('#')) {
            true => value.substring(1),
            false => value,
          };
          return Uri(
            scheme: uri.scheme,
            userInfo: uri.userInfo,
            host: uri.hasAuthority ? uri.host : null,
            port: uri.hasPort ? uri.port : null,
            path: uri.path,
            query: switch (uri.hasQuery) {
              true => uri.query,
              false => null,
            },
            fragment: switch (fragment.isEmpty) {
              true => null,
              false => fragment,
            },
          );
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    return null;
  }
}
