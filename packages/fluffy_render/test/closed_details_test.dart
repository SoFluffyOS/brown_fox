import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome keeps what a closed details holds besides its summary in a slot it
// does not render, so no author display brings it back; the page here is
// the sidebar of picocss.com, whose `nav ul { display: flex }` showed every
// closed section.
void main() {
  const css =
      'summary { display: block; height: 20px } '
      'nav ul { display: flex; height: 50px; margin: 0 } '
      'p { display: block; height: 30px; margin: 0 }';

  test('an author display does not show the content of a closed details', () {
    final doc = layoutHtml(
      '<nav><details id="d"><summary>Start</summary>'
      '<ul id="u"><li>Quick start</li></ul></details></nav>'
      '<div id="after">after</div>',
      css: css,
    );
    expect(doc.boxOf('d').height, 20);
    expect(doc.boxOf('u').height, 0);
    expect(doc.boxOf('after').y, 20);
  });

  test('text and a second summary in a closed details are hidden', () {
    final doc = layoutHtml(
      '<details id="d"><summary>One</summary>loose text'
      '<summary id="second">Two</summary><p>p</p></details>',
      css: css,
    );
    expect(doc.boxOf('d').height, 20);
    expect(doc.boxOf('second').height, 0);
  });

  test('opening the details shows its content again', () {
    final doc = layoutHtml(
      '<nav><details id="d"><summary>Start</summary>'
      '<ul id="u"><li>Quick start</li></ul></details></nav>',
      css: css,
    );
    expect(doc.boxOf('d').height, 20);
    doc.arena.setAttribute(
      doc.byId('d'),
      doc.arena.atoms.intern('open'),
      '',
    );
    doc.pump(400, 600);
    expect(doc.boxOf('d').height, 70);
    expect(doc.boxOf('u').height, 50);
  });
}
