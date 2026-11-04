import 'package:fluffy_js/fluffy_js.dart';

/// The page's cookies behind `document.cookie`: the host's jar when it
/// gives one, otherwise what the page itself wrote, kept for its lifetime.
final class PageCookies implements DocumentCookies {
  final Map<String, String> _own = {};

  /// The host's `document.cookie` value, or `null` to use the page's own.
  String? Function()? reader;

  /// Hands an assignment to `document.cookie` to the host; returns whether
  /// it took it, so the page keeps the cookie itself otherwise.
  bool Function(String cookie)? writer;

  @override
  String read() =>
      reader?.call() ??
      _own.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  @override
  void write(String cookie) {
    if (writer?.call(cookie) ?? false) return;
    final pair = cookie.split(';').first;
    final equals = pair.indexOf('=');
    if (equals <= 0) return;
    _own[pair.substring(0, equals).trim()] = pair.substring(equals + 1).trim();
  }
}
