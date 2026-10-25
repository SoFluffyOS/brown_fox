import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'body { margin: 0; font-size: 10px } section { padding: 4px } '
    '.note { position: relative } .back { float: right; width: 13px; '
    'height: 18px }';

/// A long page whose only floats sit in its last section, below what the
/// first styling pass reaches.
String _page(int sections) {
  final out = StringBuffer('<html><body>');
  for (var index = 0; index < sections; index++) {
    out.write(
      '<section id="s$index"><p>Some words in a paragraph $index</p>'
      '</section>',
    );
  }
  out.write(
    '<div class="note"><div><a class="back" id="back" href="#s0">^</a>'
    'An issue at the end</div></div></body></html>',
  );
  return out.toString();
}

FluffyDocument _open({required bool onDemand}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    styleOnDemand: onDemand,
  )..extraSheets.add(_css);
  document.loadString(_page(2000));
  return document;
}

void main() {
  test('a float first styled while layout runs is laid out in that pass', () {
    final eager = _open(onDemand: false)..pump(800, 600);
    final lazy = _open(onDemand: true);
    expect(lazy.styles.usesFloats, isFalse);
    lazy.pump(800, 600, visibleBottom: 600);
    lazy.pump(800, 600);
    final back = lazy.byId('back');
    expect(lazy.layout.width(back), 13);
    expect(lazy.layout.height(back), 18);
    expect(
      lazy.layout.borderBoxInDocument(back),
      eager.layout.borderBoxInDocument(eager.byId('back')),
    );
    expect(lazy.layout.documentHeight, eager.layout.documentHeight);
  });
}
