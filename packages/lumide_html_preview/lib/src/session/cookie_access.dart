/// Lets a page read and write its cookies through the host's jar, so
/// `document.cookie` and network requests see the same ones.
abstract interface class CookieAccess {
  /// What `document.cookie` returns for the page at [page]: the cookies
  /// a script may see, as `name=value` pairs joined by `; `.
  String cookiesFor(Uri page);

  /// An assignment to `document.cookie` on the page at [page].
  void setCookie(Uri page, String cookie);
}
