import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Broken extends ReplacedSizes {
  const _Broken();

  @override
  bool isBroken(int node) => true;
}

/// Documents shown on screens of different pixel ratios at once, as a host
/// shows a page beside other pages, each lay out and measure in their own
/// screen's pixels, whichever was laid out last. A line of 13.5px Ahem is
/// 14 tall at scale 1 and 13.5 at scale 2.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fonts = FontResolver(
    sansSerif: 'Ahem',
    monospace: 'Ahem',
    serif: 'Ahem',
  );

  FluffyDocument atScale(String html, double scale) {
    final document = FluffyDocument(
      fonts: fonts,
      replacedSizes: const _Broken(),
    );
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document.loadString(html);
    document.layout.deviceScale = scale;
    document.pump(400, 600);
    return document;
  }

  const text =
      '<div style="font:13.5px Ahem"><span id="s">x</span></div>'
      '<div id="w" style="display:inline-block"><input id="f" '
      'style="font-size:13.333px;padding:0;border:0"></div>';

  test("script reads a document's text boxes in its own screen's pixels "
      'after another document laid out for another screen', () {
    final two = atScale(text, 2);
    final one = atScale(text, 1);
    double spanHeight(FluffyDocument document) =>
        ClientRects(document.layout).of(document.byId('s')).single.height;
    expect(spanHeight(two), closeTo(13.5, 0.001));
    expect(spanHeight(one), closeTo(14, 0.001));
    expect(spanHeight(two), closeTo(13.5, 0.001));
  });

  test("a document's intrinsic widths are measured in its own screen's "
      'pixels after another document laid out for another screen', () {
    final two = atScale(text, 2);
    final one = atScale(text, 1);
    double widest(FluffyDocument document) {
      document.layout.store.invalidateAll();
      return document.layout.intrinsic.maxContent(document.byId('w'));
    }

    expect(widest(one), closeTo(177, 0.001));
    expect(widest(two), closeTo(171.5, 0.001));
    expect(widest(one), closeTo(177, 0.001));
  });

  test("a document relaid out after another screen's keeps its own scale", () {
    final two = atScale(text, 2);
    atScale(text, 1);
    two.pump(420, 600);
    expect(two.boxOf('f').width, closeTo(171.5, 0.001));
  });

  test('alt text measured for one screen is not reused for a document on '
      'another', () {
    const html =
        '<!doctype html><img id="i" alt="aaaaa bbbbb" src="x" width="100" '
        'style="display:block;font:13.5px Ahem">';
    final two = atScale(html, 2);
    final one = atScale(html, 1);
    expect(two.boxOf('i').height, closeTo(27, 0.01));
    expect(one.boxOf('i').height, closeTo(28, 0.01));
  });

  test('views sharing text styles on screens of different pixel ratios '
      'each lay out in their own', () {
    FluffyDocument sharing(double scale) {
      final document = FluffyDocument(
        fonts: fonts,
        atoms: HtmlDocumentView.sharedAtoms,
        stylePool: HtmlDocumentView.sharedStyles,
        textStyles: HtmlDocumentView.textStylesFor(fonts, scale: scale),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString('<div id="a" style="font:13.5px Ahem">x</div>');
      document.pump(400, 600);
      return document;
    }

    final two = sharing(2);
    final one = sharing(1);
    final alsoTwo = sharing(2);
    expect(identical(two.layout.text, alsoTwo.layout.text), isTrue);
    expect(identical(two.layout.text, one.layout.text), isFalse);
    expect(two.boxOf('a').height, closeTo(13.5, 0.001));
    expect(one.boxOf('a').height, closeTo(14, 0.001));
    expect(alsoTwo.boxOf('a').height, closeTo(13.5, 0.001));
  });
}
