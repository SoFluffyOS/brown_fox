import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A scroller whose timeline, made visible to the page by `timeline-scope`,
/// drives boxes beside it (a transform, an opacity, a color and a
/// translate), and a box inside it that fades in as it enters the view.
const _page =
    '<style>body { timeline-scope: --s }'
    '#s { overflow: auto; height: 200px; width: 200px; scroll-timeline: --s;'
    ' scrollbar-width: none; position: absolute; left: 0; top: 0 }'
    '#tall { height: 500px; position: relative }'
    '@keyframes grow { from { transform: scaleX(0) } to { transform: scaleX(1) } }'
    '@keyframes fade { from { opacity: 0 } to { opacity: 1 } }'
    '@keyframes col { from { background-color: rgb(255, 0, 0) }'
    ' to { background-color: rgb(0, 0, 255) } }'
    '@keyframes slide { from { translate: 0 0 } to { translate: 100px 0 } }'
    '.o { position: absolute; left: 220px; width: 100px; height: 20px;'
    ' animation-timeline: --s; animation-duration: auto;'
    ' animation-timing-function: linear; animation-fill-mode: both }'
    '#bar { top: 0; background: #000; transform-origin: 0 0;'
    ' animation-name: grow }'
    '#fade { top: 30px; background: #000; animation-name: fade }'
    '#col { top: 60px; animation-name: col }'
    '#slide { top: 90px; width: 20px; background: #000; animation-name: slide }'
    '#card { position: absolute; top: 250px; left: 0; width: 100px;'
    ' height: 100px; background: #000; animation: fade linear both;'
    ' animation-timeline: view(); animation-range: entry }</style>'
    '<div id="s"><div id="tall"><div id="card"></div></div></div>'
    '<div class="o" id="bar"></div><div class="o" id="fade"></div>'
    '<div class="o" id="col"></div><div class="o" id="slide"></div>';

const _points = [
  (240, 10),
  (260, 10),
  (270, 40),
  (270, 70),
  (250, 100),
  (263, 100),
  (280, 100),
  (50, 175),
  (50, 20),
];

/// Whether [actual] is within one step of [expected] in every channel.
Matcher _near(int expected) => predicate<int>((actual) {
  for (final shift in const [16, 8, 0]) {
    final a = (actual >> shift) & 0xFF;
    final e = (expected >> shift) & 0xFF;
    if ((a - e).abs() > 2) return false;
  }
  return true;
}, 'is close to ${expected.toRadixString(16)}');

Future<List<int>> _paintAt(double top) async {
  final document = layoutHtml(_page, width: 400, height: 300);
  document.layout.setScroll(document.byId('s'), 0, top);
  final pixels = await renderPixels(
    document,
    width: 400,
    height: 300,
    showScrollbars: false,
  );
  return [for (final (x, y) in _points) pixels.at(x, y) & 0xFFFFFF];
}

/// Boxes animated on scroll and view timelines paint at a scroll position
/// as headless Chrome 155 paints the same page scrolled there: the colors
/// below are Chrome's at each point.
void main() {
  test('at a third of the way, as Chrome paints it', () async {
    final colors = await _paintAt(100);
    const chrome = [
      0x000000, 0xFFFFFF, 0xAAAAAA, 0xAA0055, 0xFFFFFF, 0x000000, //
      0xFFFFFF, 0x7F7F7F, 0xFFFFFF,
    ];
    for (var index = 0; index < chrome.length; index++) {
      expect(colors[index], _near(chrome[index]), reason: '${_points[index]}');
    }
  });

  test('at the end of the scroll, as Chrome paints it', () async {
    final colors = await _paintAt(300);
    const chrome = [
      0x000000, 0x000000, 0x000000, 0x0000FF, 0xFFFFFF, 0xFFFFFF, //
      0xFFFFFF, 0xFFFFFF, 0x000000,
    ];
    for (var index = 0; index < chrome.length; index++) {
      expect(colors[index], _near(chrome[index]), reason: '${_points[index]}');
    }
  });
}
