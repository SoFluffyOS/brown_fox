/// What the preview needs from whatever shows it: somewhere to send console
/// output and a way to ask the user things. Lumide implements it with its
/// output panel and dialogs.
abstract interface class PreviewHost {
  /// A `console.*` line from the page.
  void console(String level, String text);

  /// An uncaught error or load warning in readable form.
  void report(String message, {required bool isError});

  /// The page set `document.title`.
  void titleChanged(String title);

  /// `window.alert`.
  void alert(String message);

  /// `window.confirm`.
  bool confirm(String message);

  /// `window.prompt`; `null` cancels.
  String? prompt(String message, String defaultValue);

  /// The page asked to open [url], an external address.
  void openExternal(String url);
}

/// A [PreviewHost] that keeps everything in lists, for tests.
final class RecordingPreviewHost implements PreviewHost {
  final List<String> consoleLines = [];
  final List<String> reports = [];
  final List<String> alerts = [];
  final List<String> opened = [];
  String title = '';
  bool confirmAnswer = true;
  String? promptAnswer;

  @override
  void console(String level, String text) => consoleLines.add(text);

  @override
  void report(String message, {required bool isError}) => reports.add(message);

  @override
  void titleChanged(String title) => this.title = title;

  @override
  void alert(String message) => alerts.add(message);

  @override
  bool confirm(String message) => confirmAnswer;

  @override
  String? prompt(String message, String defaultValue) =>
      promptAnswer ?? defaultValue;

  @override
  void openExternal(String url) => opened.add(url);
}
