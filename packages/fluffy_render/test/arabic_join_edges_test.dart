import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Arabic letters on either side of the margin, border or padding of an
// inline box stay joined, as Chrome shapes each run with the text around
// it whatever room stands between: the room parts the runs the text engine
// shapes, so a zero-width joiner is written on either side of it, as on
// either side of an edge with no room. Without them both letters took the
// forms of letters standing alone, the first box 8.5px wider than Chrome's
// (probe t375, an Arabic word in spans 24px apart).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String paragraphText(FluffyDocument doc, String id) {
    final runs = doc.layout.store.runs[doc.byId(id)] ?? const [];
    for (final run in runs) {
      final paragraph = doc.layout.inline.paragraphFor(run);
      if (paragraph is LaidParagraph) return paragraph.text;
    }
    return '';
  }

  test('letters join across the room of an inline box edge', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="d" dir="rtl">'
      '<span style="margin-left:24px">عربي</span><span>عربي</span></div>'
      '<div id="e" dir="rtl">'
      '<span style="padding-left:24px">عربي</span><span>عربي</span></div>'
      '<div id="f" dir="rtl">'
      '<span style="margin-left:24px">عربي</span> <span>عربي</span></div>',
    );
    int joiners(String id) => '‍'.allMatches(paragraphText(doc, id)).length;
    expect(joiners('d'), 2);
    expect(joiners('e'), 2);
    // A space between them parts the words anyway.
    expect(joiners('f'), 0);
  });
}
