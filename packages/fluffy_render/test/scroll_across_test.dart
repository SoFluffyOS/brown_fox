import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const wide =
      '<!DOCTYPE html><div id="w" style="width:1000px;height:20px">'
      '</div><div id="f" style="position:fixed;left:10px;top:0;width:20px;'
      'height:20px"></div>';

  double left(FluffyDocument document, String id) =>
      document.layout.borderBoxInDocument(document.byId(id)).left;

  test('a page wider than the view scrolls across to where it ends', () {
    final document = layoutHtml(wide, width: 400, height: 300);
    expect(document.layout.documentWidth, 1000);
    expect(document.layout.acrossRange, (0.0, 600.0));
    expect(document.scrollAcross(150, 0), isTrue);
    expect(document.layout.scrolledAcross, 150);
    expect(left(document, 'w'), -150);
    expect(document.scrollAcross(1000, 0), isTrue);
    expect(document.layout.scrolledAcross, 600);
    expect(document.scrollAcross(10, 0), isFalse);
    expect(document.scrollAcross(-1000, 0), isTrue);
    expect(document.layout.scrolledAcross, 0);
  });

  test('a step down leaves a page wider than the view for the scroll down', () {
    final document = layoutHtml(wide, width: 400, height: 300);
    expect(document.scrollAcross(0, 40), isFalse);
    expect(document.layout.scrolledAcross, 0);
  });

  test('script scrolls the page across and it stays where it was put', () {
    final document = layoutHtml(wide, width: 400, height: 300);
    document.scrollAcrossTo(250);
    expect(document.layout.scrolledAcross, 250);
    document.pump(400, 300);
    expect(left(document, 'w'), -250);
    document.scrollAcrossTo(5000);
    expect(document.layout.scrolledAcross, 600);
  });

  test('a fixed box stays against the view as the page scrolls across', () {
    final document = layoutHtml(wide, width: 400, height: 300);
    document.scrollAcrossTo(100);
    final shift =
        document.layout.scrolledAcross - document.layout.acrossAtLayout;
    expect(left(document, 'f') + shift, 10);
  });

  test('a page that fits the view has nothing to scroll across', () {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="width:100px">a</div>',
      width: 400,
      height: 300,
    );
    expect(document.layout.acrossRange, (0.0, 0.0));
    expect(document.scrollAcross(40, 0), isFalse);
  });
}
