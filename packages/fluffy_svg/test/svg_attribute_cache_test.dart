import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// A document drawn again after script-like edits of its arena.
final class _Live {
  _Live(String source) {
    root = SvgXmlParser(arena).parse(source);
    styles.resolveAll();
    renderer = SvgRenderer(arena: arena, styles: styles);
    final svg = arena.atoms.intern('svg');
    root = arena
        .descendants(root)
        .firstWhere(
          (node) => arena.tagAtom[node] == svg,
        );
  }

  final DocumentArena arena = DocumentArena(documentAtoms());
  late final StyleEngine styles = StyleEngine(arena);
  late final SvgRenderer renderer;
  late int root;

  int byId(String id) => arena.elementById(arena.atoms.intern(id));

  void set(String id, String name, String value) =>
      arena.setAttribute(byId(id), arena.atoms.intern(name), value);

  /// Whether the pixel at ([x], [y]) of a 20 by 20 drawing is painted.
  Future<bool> paintedAt(int x, int y) async {
    final recorder = ui.PictureRecorder();
    renderer.paint(
      ui.Canvas(recorder),
      root,
      const ui.Rect.fromLTWH(0, 0, 20, 20),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(20, 20);
    final data = await image.toByteData() ?? ByteData(0);
    picture.dispose();
    image.dispose();
    return data.getUint8((y * 20 + x) * 4 + 3) > 0;
  }
}

const String _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a path drawn again follows its new d', () async {
    final live = _Live('$_svg<path id="p" d="M0 0h5v5h-5z"/></svg>');
    expect(await live.paintedAt(2, 2), isTrue);
    live.set('p', 'd', 'M10 10h5v5h-5z');
    expect(await live.paintedAt(2, 2), isFalse);
    expect(await live.paintedAt(12, 12), isTrue);
  });

  test('an element drawn again follows its new transform', () async {
    final live = _Live('$_svg<rect id="r" width="5" height="5"/></svg>');
    expect(await live.paintedAt(2, 2), isTrue);
    live.set('r', 'transform', 'translate(10 10)');
    expect(await live.paintedAt(2, 2), isFalse);
    expect(await live.paintedAt(12, 12), isTrue);
  });

  test('a <use> drawn again shows what its new href names', () async {
    final live = _Live(
      '$_svg<defs><rect id="a" width="5" height="5"/>'
      '<rect id="b" x="10" y="10" width="5" height="5"/></defs>'
      '<use id="u" href="#a"/></svg>',
    );
    expect(await live.paintedAt(2, 2), isTrue);
    live.set('u', 'href', '#b');
    expect(await live.paintedAt(2, 2), isFalse);
    expect(await live.paintedAt(12, 12), isTrue);
  });

  test('a <use> of an element added later shows it', () async {
    final live = _Live('$_svg<use id="u" href="#late"/></svg>');
    expect(await live.paintedAt(2, 2), isFalse);
    final rect = live.arena.createElement(live.arena.atoms.intern('rect'));
    live.arena
      ..setAttribute(rect, live.arena.atoms.intern('id'), 'late')
      ..setAttribute(rect, live.arena.atoms.intern('width'), '5')
      ..setAttribute(rect, live.arena.atoms.intern('height'), '5')
      ..appendChild(live.root, rect);
    live.styles.resolveAll();
    expect(await live.paintedAt(2, 2), isTrue);
  });
}
