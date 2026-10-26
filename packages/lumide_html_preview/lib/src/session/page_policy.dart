/// What a [PagePolicy] asks to hear violations through.
typedef ViolationObserver = PolicyViolation Function(PolicyViolation violation);

/// A breach of a page's Content-Security-Policy, with the members of a
/// `SecurityPolicyViolationEvent`.
final class PolicyViolation {
  const PolicyViolation({
    required this.blockedUri,
    required this.effectiveDirective,
    required this.originalPolicy,
    this.disposition = 'enforce',
    this.documentUri = '',
    this.referrer = '',
    this.sourceFile = '',
    this.lineNumber = 0,
    this.columnNumber = 0,
    this.sample = '',
    this.statusCode = 0,
  });

  /// `inline`, `eval`, or the address that was refused.
  final String blockedUri;

  /// The directive that refused it, such as `script-src-elem`.
  final String effectiveDirective;

  /// The text of the policy that refused it.
  final String originalPolicy;

  /// `enforce`, or `report` for a policy that only reports.
  final String disposition;
  final String documentUri;
  final String referrer;
  final String sourceFile;
  final int lineNumber;
  final int columnNumber;

  /// The start of the refused code, when the policy asks for it.
  final String sample;

  /// The status of the response the document came with.
  final int statusCode;

  /// This violation with the places a host knows filled in.
  PolicyViolation placed({
    String? documentUri,
    String? referrer,
    String? sourceFile,
  }) => PolicyViolation(
    blockedUri: blockedUri,
    effectiveDirective: effectiveDirective,
    originalPolicy: originalPolicy,
    disposition: disposition,
    documentUri: documentUri ?? this.documentUri,
    referrer: referrer ?? this.referrer,
    sourceFile: sourceFile ?? this.sourceFile,
    lineNumber: lineNumber,
    columnNumber: columnNumber,
    sample: sample,
    statusCode: statusCode,
  );

  /// The members of the `securitypolicyviolation` event.
  Map<String, Object?> get eventFields => {
    'documentURI': documentUri,
    'referrer': referrer,
    'blockedURI': blockedUri,
    'violatedDirective': effectiveDirective,
    'effectiveDirective': effectiveDirective,
    'originalPolicy': originalPolicy,
    'disposition': disposition,
    'sourceFile': sourceFile,
    'statusCode': statusCode,
    'lineNumber': lineNumber,
    'columnNumber': columnNumber,
    'sample': sample,
  };
}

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
  /// Tells the policy who hears the violations of [page]: [observer] is
  /// handed each one when it happens, so it can name where it happened, and
  /// returns it as it should be reported. Reports of every kind, including
  /// those of a policy that only reports, pass through it. `null` stops
  /// listening.
  void observeViolations(Uri page, ViolationObserver? observer);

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
