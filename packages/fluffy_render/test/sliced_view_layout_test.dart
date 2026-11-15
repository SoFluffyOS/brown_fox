import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A host that styles in slices styles what the first pass left waiting a
// slice of time at a time before the frame that first lays out the view,
// which would otherwise style it one element at a time as it reached it:
// github.com's first frame styled 1,550 elements so, 65 to 130 ms of a 110
// to 175 ms stretch. Until then the host keeps what it showed
// (restyleLeft); the boxes once laid out are those of a layout in one go.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument load() =>
      FluffyDocument(
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
        )
        ..extraSheets.add(
          'html { font: 10px/12px Ahem } body { margin: 0 } '
          'p { margin: 0 0 4px } .menu { display: none }',
        )
        ..loadString(
          [
            for (var index = 0; index < 3000; index++)
              '<p id="p$index">paragraph $index with <b>some</b> <i>words</i> '
                  'in it</p>',
            '<div class="menu"><a id="hidden">menu</a></div>',
          ].join(),
        );

  test('a sliced host styles the waiting elements before its first view', () {
    final whole = load()..pump(800, 600);
    final sliced = load()..restyleSlice = const Duration(milliseconds: 1);
    expect(sliced.styles.hasWaiting, isTrue);
    sliced.pump(800, 600, visibleBottom: 600);
    expect(sliced.restyleLeft, isTrue);
    var frames = 1;
    while (sliced.restyleLeft && frames < 5000) {
      sliced.pump(800, 600, visibleBottom: 600);
      frames++;
    }
    expect(frames, greaterThan(2));
    // All but what an element styled display: none holds.
    expect(sliced.styles.hasStyle(sliced.byId('p2999')), isTrue);
    expect(sliced.styles.hasStyle(sliced.byId('hidden')), isFalse);
    for (final id in ['p0', 'p20']) {
      expect(sliced.boxOf(id).y, whole.boxOf(id).y, reason: id);
    }
    // Laid out once, a frame lays out what it needs at once.
    sliced.pump(800, 600, visibleBottom: 1200);
    expect(sliced.restyleLeft, isFalse);
  });

  test('without a slice the first frame lays out the view at once', () {
    final document = load()..pump(800, 600, visibleBottom: 600);
    expect(document.restyleLeft, isFalse);
    expect(document.styles.hasWaiting, isTrue);
  });
}
