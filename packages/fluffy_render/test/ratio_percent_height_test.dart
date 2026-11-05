import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box of no height of its own sized by aspect-ratio is that tall for the
// percentage heights of its content, as in Chrome.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a percentage height resolves against the ratio', () {
    final doc = layoutHtml(
      '<div style="width:400px"><div id="b" style="aspect-ratio:2/1">'
      '<div id="c" style="height:100%"></div></div></div>',
    );
    expect(doc.rect('b'), [0, 0, 400, 200]);
    expect(doc.rect('c'), [0, 0, 400, 200]);
  });

  test('a button centres what is shorter than its ratio', () {
    final doc = layoutHtml(
      '<div style="width:400px"><button style="width:100%;aspect-ratio:2/1;'
      'padding:0;border:0"><div id="c" style="height:50%"></div></button>'
      '</div>',
    );
    expect(doc.rect('c'), [0, 50, 400, 100]);
  });
}
