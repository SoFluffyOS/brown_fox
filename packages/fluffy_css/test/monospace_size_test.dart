import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

/// Text in the generic monospace family alone defaults to 13px, as in
/// Chrome, whose answers these are: a keyword size is taken from the
/// monospace table, a size relative to a keyword is scaled by 13/16, and a
/// size set outright is kept.
void main() {
  test('monospace text takes Chrome\'s fixed sizes', () {
    final doc = StyledDocument('''
<code id="a">x</code>
<pre id="b">x</pre>
<span id="c" style="font-family:monospace">x</span>
<span id="d" style="font-family:monospace,monospace">x</span>
<span id="e" style="font-family:'Courier New',monospace">x</span>
<span id="g" style="font-family:monospace;font-size:0.9em">x</span>
<div style="font-size:20px"><code id="h">x</code></div>
<div style="font-size:small"><code id="i">x</code></div>
<div style="font-size:1em"><code id="j">x</code></div>
<div style="font-family:monospace"><span id="l" style="font-family:sans-serif">x</span></div>
<code id="m" style="font-size:larger">x</code>
<div style="font-size:2em"><code id="n">x</code></div>
<code><span id="q" style="font-family:serif">x</span></code>
<div style="font: 16px sans-serif"><code id="r">x</code></div>
<div style="font: medium sans-serif"><code id="s">x</code></div>
<code id="t" style="font-size:x-large">x</code>
<div style="font-size:small"><span style="font-size:150%"><code id="u">x</code></span></div>
<div style="font-size:calc(1em + 2px)"><code id="v">x</code></div>
<div style="font-size:1rem"><code id="w">x</code></div>
<span id="x" style="font-family:Monaspace,monospace">x</span>
''');
    const expected = {
      'a': 13.0,
      'b': 13.0,
      'c': 13.0,
      'd': 16.0,
      'e': 16.0,
      'g': 11.7,
      'h': 20.0,
      'i': 12.0,
      'j': 13.0,
      'l': 16.0,
      'm': 15.6,
      'n': 26.0,
      'q': 16.0,
      'r': 16.0,
      's': 13.0,
      't': 20.0,
      'u': 15.84375,
      'v': 18.0,
      'w': 16.0,
      'x': 16.0,
    };
    for (final MapEntry(key: id, value: size) in expected.entries) {
      expect(doc.styleOfId(id).fontSize, closeTo(size, 0.001), reason: id);
    }
  });
}
