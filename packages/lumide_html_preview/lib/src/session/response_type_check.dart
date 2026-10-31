/// Whether a response may be used for what it was fetched for, by its
/// `Content-Type`, as the Fetch standard's checks have Chrome decide.
///
/// A script is refused when it was sent as a picture, a sound, a video or
/// CSV, and, under `X-Content-Type-Options: nosniff`, as anything but a
/// script type; a style sheet under nosniff as anything but `text/css`.
/// A refused file fails as a network error does, so the element that asked
/// for it hears `error`, and the page runs only the code Chrome runs.
///
/// A module script is held to more: it must be sent with a script type,
/// nosniff or not, and one sent with none is refused too.
abstract final class ResponseTypeCheck {
  /// Whether a response with [headers] (lowercase names) says it is
  /// JavaScript, which a module script needs.
  static bool isJavaScript(Map<String, String> headers) =>
      _isScript(_essence(headers['content-type']));

  /// Whether a response with [headers] (lowercase names) is refused for
  /// [destination], the `Sec-Fetch-Dest` it was asked for with.
  static bool refuses(String destination, Map<String, String> headers) {
    final essence = _essence(headers['content-type']);
    final isNosniff = _isNosniff(headers['x-content-type-options']);
    return switch (destination) {
      'script' => _isNeverScript(essence) || (isNosniff && !_isScript(essence)),
      'style' => isNosniff && essence != 'text/css',
      _ => false,
    };
  }

  static String _essence(String? contentType) =>
      (contentType ?? '').split(';').first.trim().toLowerCase();

  static bool _isNosniff(String? value) =>
      (value ?? '').split(',').first.trim().toLowerCase() == 'nosniff';

  static bool _isNeverScript(String essence) =>
      essence.startsWith('image/') ||
      essence.startsWith('audio/') ||
      essence.startsWith('video/') ||
      essence == 'text/csv';

  static bool _isScript(String essence) => _scriptTypes.contains(essence);

  static const _scriptTypes = {
    'application/ecmascript',
    'application/javascript',
    'application/x-ecmascript',
    'application/x-javascript',
    'text/ecmascript',
    'text/javascript',
    'text/javascript1.0',
    'text/javascript1.1',
    'text/javascript1.2',
    'text/javascript1.3',
    'text/javascript1.4',
    'text/javascript1.5',
    'text/jscript',
    'text/livescript',
    'text/x-ecmascript',
    'text/x-javascript',
  };
}
