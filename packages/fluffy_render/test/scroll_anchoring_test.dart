import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box scrolled away from its start keeps what it shows in place when
// what is above grows, as Chrome's scroll anchoring does
// (developer.mozilla.org's sidebar, scrolled to its page before its web
// font widened the entries above).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a scrolled box follows its anchor when content above it grows', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="s" style="height:100px;overflow:auto">'
      '<div id="grow" style="height:50px"></div>'
      '<div style="height:50px"></div><div style="height:50px"></div>'
      '<div id="seen" style="height:50px"></div>'
      '<div style="height:500px"></div></div></body>',
    );
    final scroller = doc.byId('s');
    doc.layout.setScroll(scroller, 0, 150);
    final before = doc.layout.borderBoxInDocument(doc.byId('seen')).top;
    doc.arena.setAttribute(
      doc.byId('grow'),
      doc.arena.atoms.intern('style'),
      'height:74px',
    );
    doc.pump(400, 300);
    expect(doc.layout.scrollOf(scroller).dy, 174);
    expect(doc.layout.borderBoxInDocument(doc.byId('seen')).top, before);
  });

  test('a box at its start is not anchored', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="s" style="height:100px;overflow:auto">'
      '<div id="grow" style="height:50px"></div>'
      '<div style="height:500px"></div></div></body>',
    );
    doc.arena.setAttribute(
      doc.byId('grow'),
      doc.arena.atoms.intern('style'),
      'height:74px',
    );
    doc.pump(400, 300);
    expect(doc.layout.scrollOf(doc.byId('s')).dy, 0);
  });
}
