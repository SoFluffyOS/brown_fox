/// The security policies of a web page as the host's network layer keeps
/// them: its Content-Security-Policy and Referrer-Policy, from the response
/// headers and from the page's own `<meta>` elements.
///
/// The session reports the `<meta>` policies before the page requests any
/// file, and asks before it runs inline script, applies an inline `<style>`
/// element of the markup or a `style` attribute, or compiles a string as
/// script. Styles script sets through `element.style` are not judged, as in
/// browsers.
abstract interface class PagePolicy {
  /// The page at [page] declared [policy] in a
  /// `<meta http-equiv="Content-Security-Policy">`.
  void declareContentSecurityPolicy(Uri page, String policy);

  /// The page at [page] declared [policy] in a `<meta name="referrer">`.
  void declareReferrerPolicy(Uri page, String policy);

  /// Whether the inline script [source] of [page], carrying [nonce], may
  /// run.
  bool allowsInlineScript(Uri page, String source, {String? nonce});

  /// Whether the event handler attribute (`onclick`, …) holding [source] on
  /// [page] may run. Nonces never apply to an attribute.
  bool allowsScriptAttribute(Uri page, String source);

  /// Whether the inline `<style>` [source] of [page], carrying [nonce], may
  /// apply.
  bool allowsInlineStyle(Uri page, String source, {String? nonce});

  /// Whether [page]'s policy judges `style` attributes at all; when it does
  /// not, every one applies without asking [allowsStyleAttribute].
  bool judgesStyleAttributes(Uri page);

  /// Whether the `style` attribute [source] of [page] may apply.
  bool allowsStyleAttribute(Uri page, String source);

  /// The directive of [page]'s policy that refuses to compile strings as
  /// script (`eval`, `new Function`, string handlers of `setTimeout`), as
  /// written, or `null` when the policy allows it.
  String? evalRefusal(Uri page);
}
