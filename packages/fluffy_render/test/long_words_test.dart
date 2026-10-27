import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int linesOf(FluffyDocument doc, String id) {
    final run = doc.layout.store.runs[doc.byId(id)]!.first;
    return doc.layout.inline.paragraphFor(run).numberOfLines;
  }

  double widthOf(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).width;

  double heightOf(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).height;

  group('a word wider than its line', () {
    test('overflows the line as one line when nothing lets it break', () {
      final doc = layoutHtml(
        '<p id="p">Quote</p>',
        css: 'p { margin: 0; width: 40px; font: 16px sans-serif }',
      );
      expect(linesOf(doc, 'p'), 1);
      final one = layoutHtml(
        '<p id="p">Q</p>',
        css: 'p { margin: 0; width: 40px; font: 16px sans-serif }',
      );
      expect(heightOf(doc, 'p'), heightOf(one, 'p'));
    });

    test('overflows in vertical text too', () {
      final doc = layoutHtml(
        '<p id="p">Quote</p>',
        css:
            'p { margin: 0; height: 40px; writing-mode: vertical-rl; '
            'font: 16px sans-serif }',
      );
      expect(linesOf(doc, 'p'), 1);
    });

    test('stays whole beside words that wrap at the line', () {
      final doc = layoutHtml(
        '<p id="p">Quote words here</p>',
        css: 'p { margin: 0; width: 40px; font: 16px sans-serif }',
      );
      expect(linesOf(doc, 'p'), 3);
    });

    for (final rule in [
      'overflow-wrap: anywhere',
      'overflow-wrap: break-word',
      'word-break: break-all',
      'word-break: break-word',
    ]) {
      test('breaks inside the word for $rule', () {
        final doc = layoutHtml(
          '<p id="p">Quote</p>',
          css: 'p { margin: 0; width: 40px; font: 16px sans-serif; $rule }',
        );
        expect(linesOf(doc, 'p'), greaterThan(1));
      });
    }

    test('breaks a word that does not fit after a word that does', () {
      final doc = layoutHtml(
        '<p id="p">An Extraordinarily</p>',
        css:
            'p { margin: 0; width: 70px; font: 16px sans-serif; '
            'overflow-wrap: break-word }',
      );
      final run = doc.layout.store.runs[doc.byId('p')]!.first;
      expect(run.layoutWidth, 70);
      expect(linesOf(doc, 'p'), greaterThan(2));
    });
  });

  group('min-content width', () {
    String page(String rule) =>
        '<span id="s" style="display: inline-block; width: min-content; '
        'font: 16px sans-serif; $rule">Supercalifragilistic word</span>';

    double minWidth(String rule) => widthOf(layoutHtml(page(rule)), 's');

    test('is the longest word by default', () {
      final plain = minWidth('');
      expect(plain, greaterThan(100));
      expect(minWidth('overflow-wrap: break-word'), plain);
      expect(minWidth('word-break: keep-all'), plain);
    });

    test('is a character or two where the word may break anywhere', () {
      // The test font gives the break points a width of their own.
      for (final rule in [
        'overflow-wrap: anywhere',
        'word-break: break-all',
        'word-break: break-word',
      ]) {
        expect(minWidth(rule), lessThan(48), reason: rule);
      }
    });

    test('with overflow-wrap: anywhere the box still lays out its words', () {
      final doc = layoutHtml(
        '<div style="display: flex; width: 100px">'
        '<div id="d" style="overflow-wrap: anywhere; font: 16px sans-serif">'
        'Supercalifragilisticexpialidocious</div></div>',
      );
      expect(widthOf(doc, 'd'), lessThanOrEqualTo(100));
      expect(linesOf(doc, 'd'), greaterThan(1));
    });
  });
}
