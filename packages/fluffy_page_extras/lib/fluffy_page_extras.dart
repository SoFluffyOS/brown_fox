/// Optional page APIs for fluffy pages: fullscreen, view transitions, the
/// async clipboard and compression streams. Add [PageExtrasExtension] to a
/// `ScriptRuntime`'s extensions; without it they are absent.
library;

export 'package:fluffy_page_extras/src/clipboard_access.dart';
export 'package:fluffy_page_extras/src/clipboard_api.dart';
export 'package:fluffy_page_extras/src/fullscreen_api.dart' show FullscreenApi;
export 'package:fluffy_page_extras/src/page_extras_extension.dart';
