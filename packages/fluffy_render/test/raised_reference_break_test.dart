import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Two references raised as superscripts, `WebAssembly[21][31]`, are text to
// Chrome, which wraps between the closing bracket of one and the opening
// bracket of the other: the first stays with the word, the second may
// start a line. Each is set apart as a box of its own here, and the two
// were glued together, a table column holding them a reference too wide
// (Wikipedia's Dart article).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a line wraps between two raised references', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:1px">'
      '<span id="s" style="display:inline-block">aa'
      '<sup id="a"><a><span>[1]</span></a></sup>'
      '<sup id="b"><a><span>[2]</span></a></sup></span></div></body>',
    );
    final first = doc.boxOf('a');
    final second = doc.boxOf('b');
    expect(doc.boxOf('s').width, closeTo(20 + first.width, 0.5));
    expect(second.x, 0);
    expect(second.y, greaterThan(first.y));
  });

  test('a raised reference stays with the word before and after it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:1px">'
      '<span id="s" style="display:inline-block">aa<sup id="a">[1]</sup>bb'
      '</span></div></body>',
    );
    expect(doc.boxOf('s').width, closeTo(40 + doc.boxOf('a').width, 0.5));
  });
}
