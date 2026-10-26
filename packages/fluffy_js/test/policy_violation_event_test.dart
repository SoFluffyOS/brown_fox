import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('a policy violation is a task that bubbles to document and window', () {
    final harness = DomHarness(
      '<html><body><button id="b">x</button></body></html>',
    )..load();
    harness.run(
      'globalThis.seen = [];'
      'const note = (where) => (e) => seen.push(where + ":" + e.blockedURI'
      ' + ":" + e.target.nodeName + ":" + e.eventPhase);'
      'document.addEventListener("securitypolicyviolation", note("doc"));'
      'window.addEventListener("securitypolicyviolation", note("win"));'
      'document.getElementById("b").addEventListener('
      '"securitypolicyviolation", note("el"));',
    );
    harness.runtime.firePolicyViolation(harness.byId('b'), {
      'blockedURI': 'inline',
      'violatedDirective': 'script-src-attr',
    });
    expect(harness.show('result = seen.length'), '0');
    harness.advance(1);
    expect(
      harness.show('result = seen.join()'),
      "'el:inline:BUTTON:2,doc:inline:BUTTON:3,win:inline:BUTTON:3'",
    );
  });

  test('the event carries the fields of SecurityPolicyViolationEvent', () {
    final harness = DomHarness('<html><body></body></html>')..load();
    harness.run(
      'document.addEventListener("securitypolicyviolation", (e) => {'
      ' globalThis.result = [e instanceof SecurityPolicyViolationEvent,'
      ' e.type, e.bubbles, e.composed, e.cancelable, e.documentURI,'
      ' e.blockedURI, e.violatedDirective, e.effectiveDirective,'
      ' e.originalPolicy, e.disposition, e.statusCode, e.lineNumber,'
      ' e.sample === "", e.referrer === ""].join("|") });',
    );
    harness.runtime.firePolicyViolation(0, {
      'documentURI': 'https://a.example/',
      'blockedURI': 'eval',
      'violatedDirective': 'script-src',
      'effectiveDirective': 'script-src',
      'originalPolicy': "script-src 'self'",
      'disposition': 'report',
      'statusCode': 200,
    });
    harness.advance(1);
    expect(
      harness.show('result'),
      '"true|securitypolicyviolation|true|true|false|https://a.example/|eval|'
      "script-src|script-src|script-src 'self'|report|200|0|true|true\"",
    );
  });
}
