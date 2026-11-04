import 'package:fluffy_js/fluffy_js.dart';

/// The page's cookies behind `document.cookie`: the host's jar when it
/// gives one, otherwise what the page itself wrote, kept for its lifetime.
final class PageCookies implements DocumentCookies {
  PageCookies(this.host);

  /// Where the host's jar, [HostServices.cookies], is.
  final HostServices host;

  final Map<String, String> _own = {};

  @override
  String read() =>
      host.cookies?.read() ??
      _own.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  @override
  void write(String cookie) {
    if (host.cookies?.write(cookie) ?? false) return;
    final pair = cookie.split(';').first;
    final equals = pair.indexOf('=');
    if (equals <= 0) return;
    _own[pair.substring(0, equals).trim()] = pair.substring(equals + 1).trim();
  }
}
