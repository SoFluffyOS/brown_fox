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
  /// script setting `location`. [newTab] is set for `target="_blank"`;
  /// [background] with it asks for the new tab to open behind the current
  /// one, as a middle click does; [body] is set when a form posts.
  /// [referrerPolicy] is the link's own policy, which overrides the page's:
  /// `no-referrer` for `rel=noreferrer` or the `noreferrer` feature of
  /// `window.open`, or the token of a `referrerpolicy` attribute. A new tab
  /// never has an opener.
  void navigate(
    Uri uri, {
    bool newTab = false,
    bool background = false,
    NavigationBody? body,
    String? referrerPolicy,
  });

  /// A link to another place in the same page scrolled it: [uri] is the
  /// page's address with the new fragment.
  void fragmentNavigated(Uri uri);
}

/// A [NavigationHost] that records what it was asked, for tests.
final class RecordingNavigationHost extends RecordingPreviewHost
    implements NavigationHost {
  final List<
    ({
      Uri uri,
      bool newTab,
      bool background,
      NavigationBody? body,
      String? referrerPolicy,
    })
  >
  navigations = [];
  final List<Uri> fragments = [];

  @override
  void navigate(
    Uri uri, {
    bool newTab = false,
    bool background = false,
    NavigationBody? body,
    String? referrerPolicy,
  }) => navigations.add((
    uri: uri,
    newTab: newTab,
    background: background,
    body: body,
    referrerPolicy: referrerPolicy,
  ));

  @override
  void fragmentNavigated(Uri uri) => fragments.add(uri);
}
