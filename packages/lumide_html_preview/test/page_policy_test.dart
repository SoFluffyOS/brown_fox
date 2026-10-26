import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/index.html';

final class _Policy implements PagePolicy {
  final List<String> declared = [];
  final List<(String, String?)> scripts = [];

  @override
  void declareContentSecurityPolicy(Uri page, String policy) =>
      declared.add('csp $page $policy');

  @override
  void declareReferrerPolicy(Uri page, String policy) =>
      declared.add('referrer $page $policy');

  @override
  bool allowsInlineScript(Uri page, String source, {String? nonce}) {
    scripts.add((source.trim(), nonce));
    return nonce == 'good';
  }

  @override
  bool allowsInlineStyle(Uri page, String source, {String? nonce}) =>
      nonce == 'good';

  final List<String> handlerTexts = [];

  @override
  bool allowsScriptAttribute(Uri page, String source) {
    handlerTexts.add(source);
    final allowed = source.contains('allowed');
    if (!allowed) {
      _violated(
        const PolicyViolation(
          blockedUri: 'inline',
          effectiveDirective: 'script-src-attr',
          originalPolicy: "script-src 'none'",
        ),
      );
    }
    return allowed;
  }

  ViolationObserver? observer;
  final List<PolicyViolation> reported = [];

  @override
  void observeViolations(Uri page, ViolationObserver? observer) =>
      this.observer = observer;

  void _violated(PolicyViolation violation) {
    final placed = observer?.call(violation) ?? violation;
    reported.add(placed);
  }

  /// Whether style attributes are judged, as a `style-src` without
  /// `'unsafe-inline'` would.
  bool styleAttributes = false;
  final List<String> styleTexts = [];

  @override
  bool judgesStyleAttributes(Uri page) => styleAttributes;

  @override
  bool allowsStyleAttribute(Uri page, String source) {
    styleTexts.add(source);
    return source.contains('green');
  }

  /// The directive refusing eval, as a `script-src` without
  /// `'unsafe-eval'` would.
  String? evalDirective;

  @override
  String? evalRefusal(Uri page) {
    final directive = evalDirective;
    if (directive == null) return null;
    _violated(
      PolicyViolation(
        blockedUri: 'eval',
        effectiveDirective: 'script-src',
        originalPolicy: directive,
        statusCode: 200,
      ),
    );
    return directive;
  }
}

PreviewSession _session(_Policy policy, RecordingNavigationHost host) {
  final preview = PreviewSession(
    sources: FileSystemSources(),
    host: host,
    entryPath: _pageUrl,
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    remote: _EmptyFetcher(),
    policy: policy,
  );
  addTearDown(preview.dispose);
  return preview;
}

void main() {
  test('meta policies are declared and inline code is judged', () {
    final policy = _Policy();
    final host = RecordingNavigationHost();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _pageUrl,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _EmptyFetcher(),
      policy: policy,
    );
    addTearDown(preview.dispose);
    preview.reload(
      '<html><head>'
      '<meta http-equiv="Content-Security-Policy" '
      "content=\"script-src 'nonce-good'\">"
      '<meta name="referrer" content="no-referrer">'
      '<style>#a { color: rgb(255, 0, 0) }</style>'
      '<style nonce="good">#b { color: rgb(0, 0, 255) }</style>'
      '</head><body><p id="a">a</p><p id="b">b</p>'
      '<script>document.title = "bad"</script>'
      '<script nonce="good">document.getElementById("b").textContent = "ran"'
      '</script></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    expect(policy.declared, [
      "csp $_pageUrl script-src 'nonce-good'",
      'referrer $_pageUrl no-referrer',
    ]);
    expect(policy.scripts.map((script) => script.$2), [null, 'good']);
    final arena = preview.document.arena;
    expect(arena.textContent(preview.document.byId('b')), 'ran');
    expect(preview.title, isNot('bad'));
    final styles = preview.document.styles;
    expect(styles.styleOf(preview.document.byId('a')).color, 0xFF000000);
    expect(styles.styleOf(preview.document.byId('b')).color, 0xFF0000FF);
  });

  test('style attributes the policy refuses do not apply', () {
    final policy = _Policy()..styleAttributes = true;
    final host = RecordingNavigationHost();
    final preview = _session(policy, host);
    preview.reload(
      '<html><body><p id="a" style="color: red">a</p>'
      '<p id="b" style="color: green">b</p><p id="c" style="color: red">c</p>'
      '<script nonce="good">'
      'document.getElementById("c").style.color = "blue"</script>'
      '</body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    final styles = preview.document.styles;
    expect(styles.styleOf(preview.document.byId('a')).color, 0xFF000000);
    expect(styles.styleOf(preview.document.byId('b')).color, 0xFF008000);
    expect(styles.styleOf(preview.document.byId('c')).color, 0xFF0000FF);
    expect(policy.styleTexts.where((text) => text == 'color: red'), [
      'color: red',
    ]);
    expect(
      host.reports.where((report) => report.contains('style attribute')),
      hasLength(1),
    );
  });

  test('style attributes are not asked about when the policy allows all', () {
    final policy = _Policy();
    final preview = _session(policy, RecordingNavigationHost());
    preview.reload(
      '<html><body><p id="a" style="color: red">a</p></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    final styles = preview.document.styles;
    expect(styles.styleOf(preview.document.byId('a')).color, 0xFFFF0000);
    expect(policy.styleTexts, isEmpty);
  });

  test('eval is refused when the policy has no unsafe-eval', () {
    final policy = _Policy()..evalDirective = "script-src 'self'";
    final host = RecordingNavigationHost();
    final preview = _session(policy, host);
    preview.reload(
      '<html><body><p id="out"></p><script nonce="good">'
      'let answer; try { answer = eval("1 + 1"); }'
      ' catch (error) { answer = error.name; }'
      'document.getElementById("out").textContent = answer;'
      '</script></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    final arena = preview.document.arena;
    expect(arena.textContent(preview.document.byId('out')), 'EvalError');
    expect(
      host.reports.where((report) => report.contains("'unsafe-eval'")),
      hasLength(1),
    );
  });

  test('on-attributes are judged as attributes, never by nonce', () {
    final policy = _Policy();
    final preview = _session(policy, RecordingNavigationHost());
    preview.reload(
      '<html><body><p id="a" onclick="this.textContent = \'allowed\'">a</p>'
      '<p id="b" onclick="this.textContent = \'ran\'">b</p>'
      '<script nonce="good">'
      'document.getElementById("a").click();'
      'document.getElementById("b").click();</script>'
      '</body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    final arena = preview.document.arena;
    expect(arena.textContent(preview.document.byId('a')), 'allowed');
    expect(arena.textContent(preview.document.byId('b')), 'b');
    expect(policy.handlerTexts, hasLength(2));
    expect(policy.scripts.map((script) => script.$2), ['good']);
  });

  test('violations reach script as events on the element or the document', () {
    final policy = _Policy()..evalDirective = "script-src 'self'";
    final preview = _session(policy, RecordingNavigationHost());
    preview.reload(
      '<html><body><p id="out"></p>'
      '<button id="b" onclick="this.textContent = \'ran\'">b</button>'
      '<script nonce="good">'
      'const seen = [];'
      'window.addEventListener("securitypolicyviolation", (e) => seen.push('
      ' [e.target.nodeName, e.blockedURI, e.effectiveDirective,'
      ' e.disposition, e.documentURI, e.sourceFile, e.statusCode].join(" ")));'
      'try { eval("1"); } catch (error) {}'
      'document.getElementById("b").click();'
      'seen.push("sync " + seen.length);'
      'setTimeout(() => {'
      ' document.getElementById("out").textContent = seen.join("|"); }, 5);'
      '</script></body></html>',
      entryPath: _pageUrl,
    );
    preview.document.pump(400, 300);
    preview.runtime?.tick(const Duration(milliseconds: 40));
    final arena = preview.document.arena;
    expect(
      arena.textContent(preview.document.byId('out')),
      'sync 0|'
      '#document eval script-src enforce $_pageUrl $_pageUrl 200|'
      'BUTTON inline script-src-attr enforce $_pageUrl $_pageUrl 0',
    );
    expect(policy.reported, hasLength(2));
    expect(policy.reported.first.documentUri, _pageUrl);
  });

  test('a local file is not judged', () {
    final policy = _Policy();
    final preview = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingNavigationHost(),
      entryPath: '/tmp/page.html',
      policy: policy,
    );
    addTearDown(preview.dispose);
    preview.reload('<script>document.title = "x"</script>');
    expect(policy.scripts, isEmpty);
    expect(policy.declared, isEmpty);
  });
}

final class _EmptyFetcher implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(
    status: 404,
    bytes: Uint8List(0),
    url: url.toString(),
  );
}
