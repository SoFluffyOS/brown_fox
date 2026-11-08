import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline box under `white-space: nowrap` in a paragraph that wraps
/// breaks nowhere, after a hyphen or a slash neither, as in Chrome: it moves
/// to the next line whole (shoelace's `<sl-icon-button>` code).
List<double> _ltrb(dynamic rect) => [
  for (final value in [rect.left, rect.top, rect.right, rect.bottom])
    (value as double).roundToDouble(),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a no-wrap box with a hyphen moves to the next line whole', () {
    final page = layoutHtml(
      '<div style="width:230px;font:10px/10px Ahem">aaaa bbbb cccc ddd '
      '<code id="c" style="white-space:nowrap">&lt;sl-icon-button&gt;</code>'
      '. <span id="d" style="white-space:nowrap">a/b-c d</span></div>',
    );
    final rects = ClientRects(page.layout);
    expect(_ltrb(rects.of(page.byId('c')).single), [0, 10, 160, 20]);
    expect(rects.of(page.byId('d')).single.width, 70);
    final text = page.arena.flatFirstChild(page.byId('c'));
    expect(_ltrb(rects.textRects(text, 4, 8).single), [40, 10, 80, 20]);
  });

  test('a pre box with a hyphen in a paragraph that wraps moves to the '
      'next line whole too', () {
    // `white-space: pre` wraps no more than `nowrap`: w3.org's
    // `[data-link-type=biblio] { white-space: pre }` kept "[CSS-FLEXBOX-1]"
    // whole in Chrome, where the engine broke it after "CSS-".
    final page = layoutHtml(
      '<!DOCTYPE html><div style="width:245px;font:10px/10px Ahem">'
      'aaaa bbbb cccc ddd '
      '<a id="c" style="white-space:pre">eeee-ffff</a>.</div>',
    );
    final rects = ClientRects(page.layout);
    expect(_ltrb(rects.of(page.byId('c')).single), [0, 10, 90, 20]);
    final text = page.arena.flatFirstChild(page.byId('c'));
    expect(_ltrb(rects.textRects(text, 5, 9).single), [50, 10, 90, 20]);
  });

  test('a space between two elements of a no-wrap box breaks no more than '
      'one inside them', () {
    // The space waited for the element after it and was written in the
    // block's white space, where a line may break: the second `<a>` of
    // w3.org's `<span style="white-space:nowrap">[ <a>…</a> <a>…</a> ]`
    // grammar lines ended up on the next line alone.
    final page = layoutHtml(
      '<!DOCTYPE html><div style="width:245px;font:10px/10px Ahem">'
      'aaaa bbbb cccc ddd <span id="s" style="white-space:nowrap">'
      '<b id="e">eeee</b> <b id="f">ffff</b></span></div>',
    );
    final rects = ClientRects(page.layout);
    expect(_ltrb(rects.of(page.byId('e')).single), [0, 10, 40, 20]);
    expect(_ltrb(rects.of(page.byId('f')).single), [50, 10, 90, 20]);
  });
}
