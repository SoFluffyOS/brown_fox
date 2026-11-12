import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A `nowrap` block with `text-overflow: ellipsis` that clips its overflow
/// cuts each line too wide for its line box where its ellipsis fits after
/// it, as Chrome does, and keeps every line a forced break starts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cut =
      'font:10px/10px x;width:100px;white-space:nowrap;overflow:hidden;'
      'text-overflow:ellipsis';

  LaidParagraph laid(String style, String text) {
    final page = layoutHtml('<div id=c style="$style">$text</div>');
    final runs = page.layout.store.runs[page.byId('c')] ?? const [];
    final paragraph = page.layout.inline.paragraphFor(runs.single);
    expect(paragraph, isA<LaidParagraph>());
    return paragraph as LaidParagraph;
  }

  test('a line too wide is cut where the ellipsis fits', () {
    expect(laid(cut, 'abcdefghijklmno pq').overflowCuts, [(0, 90.0)]);
  });

  test('a line that fits is not cut', () {
    expect(laid(cut, 'abcdefgh').overflowCuts, isEmpty);
  });

  test('each line a forced break starts is kept and cut on its own', () {
    final paragraph = laid(cut, 'abcdefghijklmno<br>abc<br>abcdefghijklmnop');
    expect(paragraph.numberOfLines, 3);
    expect(paragraph.overflowCuts, [(0, 90.0), (2, 90.0)]);
    final page = layoutHtml(
      '<div id=c style="$cut">abcdefghijklmno<br>abcdefghijklmno</div>',
    );
    expect(page.boxOf('c').height, 20);
  });

  test('visible overflow and wrapping text are not cut', () {
    expect(
      laid(
        'font:10px/10px x;width:100px;white-space:nowrap;'
            'text-overflow:ellipsis',
        'abcdefghijklmno pq',
      ).overflowCuts,
      isEmpty,
    );
    expect(
      laid(
        'font:10px/10px x;width:100px;overflow:hidden;text-overflow:ellipsis',
        'abcdefghijklmno pq',
      ).overflowCuts,
      isEmpty,
    );
  });

  test('a box as wide as its text is not cut', () {
    const fits =
        'font:10px/10px x;white-space:nowrap;overflow:hidden;'
        'text-overflow:ellipsis';
    for (final outer in ['', 'display:flex', 'display:inline-flex']) {
      for (final own in [
        'display:inline-block',
        'float:left',
        'width:max-content',
        '',
      ]) {
        final page = layoutHtml(
          '<div style="$outer"><span id=c style="$fits;$own">'
          'Code Issues master</span></div>',
        );
        final runs = page.layout.store.runs[page.byId('c')] ?? const [];
        if (runs.isEmpty) continue;
        final paragraph = page.layout.inline.paragraphFor(runs.single);
        if (paragraph is! LaidParagraph) continue;
        expect(paragraph.overflowCuts, isEmpty, reason: '$outer $own');
      }
    }
  });
}
