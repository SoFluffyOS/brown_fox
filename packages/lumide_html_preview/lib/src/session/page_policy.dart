/// The security policies of a web page as the host's network layer keeps
/// them: its Content-Security-Policy and Referrer-Policy, from the response
/// headers and from the page's own `<meta>` elements.
///
/// The session reports the `<meta>` policies before the page requests any
/// file, and asks before it runs inline script or applies an inline
/// `<style>` element of the markup. Style attributes and styles that script
/// adds are not judged.
abstract interface class PagePolicy {
  /// The page at [page] declared [policy] in a
  /// `<meta http-equiv="Content-Security-Policy">`.
  void declareContentSecurityPolicy(Uri page, String policy);

  /// The page at [page] declared [policy] in a `<meta name="referrer">`.
  void declareReferrerPolicy(Uri page, String policy);

  /// Whether the inline script [source] of [page] may run: a `<script>`
  /// carrying [nonce], or an `on…` attribute, which carries none.
  bool allowsInlineScript(Uri page, String source, {String? nonce});

  /// Whether the inline `<style>` [source] of [page], carrying [nonce], may
  /// apply.
  bool allowsInlineStyle(Uri page, String source, {String? nonce});
}
