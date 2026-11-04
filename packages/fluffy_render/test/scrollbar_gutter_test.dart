import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Recorded from headless Chrome 155 with its scrollbars hidden.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String box(String id, String style) =>
      '<div id="$id" style="width:200px;height:50px;$style">'
      '<div id="${id}i" style="height:10px"></div></div>';

  test('a stable gutter keeps a scrollbar\'s room in a box that scrolls or '
      'clips', () {
    final doc = layoutHtml(
      '<html><body style="margin:0">'
      '${box('a', 'overflow:auto;scrollbar-gutter:stable')}'
      '${box('b', 'overflow:auto;scrollbar-gutter:stable;scrollbar-width:thin')}'
      '${box('c', 'overflow-y:scroll')}'
      '${box('d', 'overflow:auto;scrollbar-gutter:stable both-edges')}'
      '${box('f', 'scrollbar-gutter:stable')}'
      '${box('g', 'overflow:hidden;scrollbar-gutter:stable')}'
      '${box('h', 'overflow:auto;scrollbar-gutter:stable;scrollbar-width:none')}'
      '${box('x', 'overflow-x:auto;scrollbar-gutter:stable')}'
      '</body></html>',
    );
    List<double> inner(String id) => [
      doc.boxOf('${id}i').x,
      doc.boxOf('${id}i').width,
    ];
    expect(inner('a'), [0, 185]);
    expect(inner('b'), [0, 190]);
    expect(inner('c'), [0, 200]);
    expect(inner('d'), [15, 170]);
    expect(inner('f'), [0, 200]);
    expect(inner('g'), [0, 185]);
    expect(inner('h'), [0, 200]);
    expect(inner('x'), [0, 185]);
  });

  test('a stable gutter on the root narrows the view the page is laid out '
      'in', () {
    final doc = layoutHtml(
      '<html style="scrollbar-gutter:stable"><body id="b" style="margin:0">'
      '</body></html>',
    );
    expect(doc.boxOf('b').width, 385);
  });
}
