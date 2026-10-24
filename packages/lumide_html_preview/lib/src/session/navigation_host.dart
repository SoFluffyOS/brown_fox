import 'package:lumide_html_preview/src/session/preview_host.dart';

/// A request body a form submission sends along with its navigation.
final class NavigationBody {
  const NavigationBody({required this.contentType, required this.text});

  final String contentType;
  final String text;
}

/// A [PreviewHost] that can also move to other web pages, as a browser tab
/// does. Hosts that do not implement it, like Lumide, keep the old behavior:
/// local files load in place and web addresses go to [PreviewHost.openExternal].
abstract interface class NavigationHost {
  /// The page asked to load [uri]: a followed link, a submitted form or a
  /// script setting `location`. [newTab] is set for `target="_blank"`; [body]
  /// is set when a form posts.
  void navigate(Uri uri, {bool newTab = false, NavigationBody? body});
}

/// A [NavigationHost] that records what it was asked, for tests.
final class RecordingNavigationHost extends RecordingPreviewHost
    implements NavigationHost {
  final List<({Uri uri, bool newTab, NavigationBody? body})> navigations = [];

  @override
  void navigate(Uri uri, {bool newTab = false, NavigationBody? body}) =>
      navigations.add((uri: uri, newTab: newTab, body: body));
}
