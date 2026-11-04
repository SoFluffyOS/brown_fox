import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

final _fonts = FontResolver(
  sansSerif: 'Ahem',
  monospace: 'Ahem',
  serif: 'Ahem',
);

/// A host that draws `<pre>` itself as a box half as tall as it is wide,
/// and `<kbd>` as a 30 by 20 box whose baseline is 15px down.
final class _HostBoxes extends ReplacedSizes {
  final List<double> widthsAsked = [];
  var givesBaseline = true;

  bool _is(DocumentArena arena, int node, String tag) =>
      arena.atoms.resolve(arena.tagAtom[node]) == tag;

  @override
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    if (_is(arena, node, 'pre')) {
      return (width: 0, height: 0, ratio: false);
    }
    if (_is(arena, node, 'kbd')) {
      return (width: 30, height: 20, ratio: false);
    }
    return super.measure(arena, node, style);
  }

  @override
  bool fillsContainer(DocumentArena arena, int node) =>
      _is(arena, node, 'pre') || super.fillsContainer(arena, node);

  @override
  double? heightAt(DocumentArena arena, int node, double width) {
    if (!_is(arena, node, 'pre')) return null;
    widthsAsked.add(width);
    return width / 2;
  }

  @override
  double? baselineOf(DocumentArena arena, int node) =>
      switch (givesBaseline && _is(arena, node, 'kbd')) {
        true => 15,
        false => null,
      };
}

int _first(FluffyDocument document, String tag) {
  final arena = document.arena;
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) &&
        arena.atoms.resolve(arena.tagAtom[node]) == tag) {
      return node;
    }
  }
  return -1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a host box fills its line and is as tall as the host says at that '
      'width', () {
    final host = _HostBoxes();
    final document = FluffyDocument(fonts: _fonts, replacedSizes: host)
      ..extraSheets.add('body { margin: 0 } pre { margin: 8px 10px }');
    document.loadString('<pre><code>hidden text</code></pre><p>after</p>');
    document.pump(400, 300);
    final pre = _first(document, 'pre');
    final box = document.layout.borderBoxInDocument(pre);
    expect(box.left, 10);
    expect(box.width, 380);
    expect(box.height, 190);
    expect(host.widthsAsked, contains(380));
    final after = document.layout.borderBoxInDocument(_first(document, 'p'));
    expect(after.top, greaterThanOrEqualTo(box.bottom));
  });

  test('an inline host box stands on the line at the baseline it gives', () {
    double topOf({required bool withBaseline}) {
      final host = _HostBoxes()..givesBaseline = withBaseline;
      final document = FluffyDocument(fonts: _fonts, replacedSizes: host)
        ..extraSheets.add('body { margin: 0; font: 40px/60px Ahem }');
      document.loadString('<p style="margin:0">ab<kbd>x</kbd>cd</p>');
      document.pump(400, 300);
      final box = document.layout.borderBoxInDocument(_first(document, 'kbd'));
      expect(box.width, 30);
      expect(box.height, 20);
      return box.top;
    }

    // Standing on its bottom edge, the box rises 20px above the baseline;
    // on the baseline it gives, 15px.
    expect(topOf(withBaseline: true) - topOf(withBaseline: false), 5);
  });
}
