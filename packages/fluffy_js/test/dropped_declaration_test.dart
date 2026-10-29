import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Each rule holds a value and, after it, a value that is not one. Chrome 155
// drops the second declaration and the first one applies; the engine used to
// take the second whatever it held, so the page read it back as written.
const _sheet =
    '#a{transform:translateX(5px);transform:translateX(5px) bogus}'
    '#b{box-shadow:0 0 1px red;box-shadow:1px}'
    '#c{transition-duration:1s;transition:opacity 1s 1s 1s}'
    '#d{animation-name:spin;animation-name:1a}'
    '#f{background-clip:text;background-clip:bogus}'
    '#g{will-change:transform;will-change:none, transform}'
    '#h{filter:blur(2px);filter:blur(-2px)}'
    '#j{contain:layout;contain:size inline-size}'
    '#k{list-style-type:square;list-style:square square circle bogus}'
    '#l{color-scheme:dark;color-scheme:dark inherit}'
    '#m{font-family:serif;font-family:12px}'
    '#n{content:"a";content:attr()}'
    '#p{grid-column-start:2;grid-column-start:span}'
    '#q{background-color:red;background:red red}';

const _rows = <(String, String, String)>[
  ('a', 'transform', 'matrix(1, 0, 0, 1, 5, 0)'),
  ('b', 'boxShadow', 'rgb(255, 0, 0) 0px 0px 1px 0px'),
  ('c', 'transitionDuration', '1s'),
  ('d', 'animationName', 'spin'),
  ('f', 'backgroundClip', 'text'),
  ('g', 'willChange', 'transform'),
  ('h', 'filter', 'blur(2px)'),
  ('j', 'contain', 'layout'),
  ('k', 'listStyleType', 'square'),
  ('l', 'colorScheme', 'dark'),
  ('m', 'fontFamily', 'serif'),
  ('n', 'content', '"a"'),
  ('p', 'gridColumnStart', '2'),
  ('q', 'backgroundColor', 'rgb(255, 0, 0)'),
];

void main() {
  test('a declaration that is not a value leaves the one before it', () {
    final divs = [for (final (id, _, _) in _rows) '<div id="$id"></div>'];
    final dom = DomHarness('<style>$_sheet</style>${divs.join()}');
    final differing = <String>[];
    for (final (id, property, expected) in _rows) {
      final read =
          '${dom.run("""
        result = getComputedStyle(document.getElementById('$id')).$property;
      """)}';
      if (read != expected) differing.add('$id $property: $read not $expected');
    }
    expect(differing, isEmpty);
  });
}
