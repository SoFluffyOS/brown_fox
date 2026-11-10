import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Inside text that does not wrap (white-space: nowrap or pre), an image or
// an inline block is no place to break a line, before it or after it, as
// Chrome keeps such text whole: the text engine breaks around an object
// wherever it may. Where the box only starts a nowrap element, the break
// before it is the text around's to give: a reference after a word and a
// full stop still starts the next line (Wikipedia's `.reference`, nowrap).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a nowrap box holding an image wraps whole', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:200px">'
      '<span id="a" style="white-space:nowrap;margin:0 20px">'
      '<img style="width:30px;height:10px">xxxx</span> '
      '<span id="b" style="white-space:nowrap;margin:0 20px">'
      '<img style="width:30px;height:10px">xxxx</span></div>',
    );
    final rects = ClientRects(doc.layout);
    final a = rects.of(doc.byId('a'));
    final b = rects.of(doc.byId('b'));
    // Each box is 70 wide with 40 of margins: the second goes whole to the
    // next line.
    expect(a, hasLength(1));
    expect(b, hasLength(1));
    expect(b.single.top, greaterThan(a.single.bottom - 0.01));
    expect(b.single.left, closeTo(20, 0.01));
  });

  test('an inline block in nowrap text keeps the text after it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:100px">xxxx '
      '<span id="a" style="white-space:nowrap">yy'
      '<b style="display:inline-block;width:20px;height:10px"></b>'
      'zzzz</span></div>',
    );
    final rects = ClientRects(doc.layout);
    // "yy", the box and "zzzz" are 80 wide: they leave "xxxx " whole.
    expect(rects.of(doc.byId('a')), hasLength(1));
    expect(rects.of(doc.byId('a')).single.left, closeTo(0, 0.01));
  });

  test('a nowrap reference after a full stop may start the next line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:140px"><span id="w">aaaa bbbbbbbb.</span>'
      '<sup id="r" style="white-space:nowrap">[4]</sup> cc</div>',
    );
    final rects = ClientRects(doc.layout);
    // The words fill the first line; the reference starts the second.
    expect(rects.of(doc.byId('w')), hasLength(1));
    expect(rects.of(doc.byId('r')).single.left, closeTo(0, 0.01));
  });
}
