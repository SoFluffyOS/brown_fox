import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a picture in a row takes its width from the height it is given '
      'through its ratio, unless its width attribute gives one', () {
    final doc = layoutHtml(
      '<div style="display:flex;height:30px;width:200px">'
      '<svg id="a" width="28" height="28" viewBox="0 0 28 28" '
      'style="height:100%;width:auto"></svg><svg id="b" width="28" '
      'height="28" viewBox="0 0 28 28" style="height:100%"></svg></div>',
      width: 400,
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('a')).width, 30);
    expect(doc.layout.borderBoxInDocument(doc.byId('b')).width, 28);
  });

  test('the width and height attributes of an svg take units', () {
    final doc = layoutHtml(
      '<div style="font-size:14px"><svg id="a" viewBox="0 0 24 24" '
      'height="1em"></svg><svg id="b" width="2em" viewBox="0 0 10 5">'
      '</svg><svg id="c" width="0.5in" height="12pt"></svg></div>',
      width: 400,
    );
    List<double> size(String id) {
      final box = doc.layout.borderBoxInDocument(doc.byId(id));
      return [box.width, box.height];
    }

    expect(size('a'), [14, 14]);
    expect(size('b'), [28, 14]);
    expect(size('c'), [48, 16]);
  });

  test('an svg with a viewBox and no size fills its container', () {
    final doc = layoutHtml(
      '<div style="width:200px"><svg id="s" viewBox="0 0 10 5"></svg></div>',
      width: 400,
    );
    final box = doc.layout.borderBoxInDocument(doc.byId('s'));
    expect(box.width, 200);
    expect(box.height, 100);
  });

  test('a picture sized by its height alone takes its width from its shape '
      'in a flex row', () {
    final doc = layoutHtml(
      '<div style="display:flex;align-items:center">'
      '<svg id="s" viewBox="0 0 880 166" style="height:28px"></svg>'
      '<svg id="t" viewBox="0 0 24 24" style="height:20px"></svg>'
      '<span id="after">x</span></div>',
      width: 600,
    );
    final logo = doc.layout.borderBoxInDocument(doc.byId('s'));
    expect(logo.width, closeTo(148.4, 0.1));
    expect(logo.height, 28);
    final icon = doc.layout.borderBoxInDocument(doc.byId('t'));
    expect(icon.width, 20);
    expect(
      doc.layout.borderBoxInDocument(doc.byId('after')).left,
      closeTo(168.4, 0.1),
    );
  });

  test('an svg grid item takes the width of its grid area', () {
    final doc = layoutHtml(
      '<div style="display:grid;width:16px;height:16px"><svg id="s" viewBox="0 0 16 16"></svg></div>',
      width: 400,
    );
    final box = doc.layout.borderBoxInDocument(doc.byId('s'));
    expect(box.width, 16);
    expect(box.height, 16);
  });

  test('width and height attributes and a missing viewBox keep the defaults', () {
    final doc = layoutHtml(
      '<div style="width:500px"><svg id="a" width="24" height="12" viewBox="0 0 2 1"></svg>'
      '<svg id="b"></svg></div>',
      width: 600,
    );
    final sized = doc.layout.borderBoxInDocument(doc.byId('a'));
    expect(sized.width, 24);
    expect(sized.height, 12);
    final plain = doc.layout.borderBoxInDocument(doc.byId('b'));
    expect(plain.width, 300);
    expect(plain.height, 150);
  });

  test('an svg that fills its container adds nothing to the container\'s '
      'intrinsic width, as in Chrome', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="ib" style="display:inline-block">'
      '<svg id="a" viewBox="0 0 24 24"></svg></div>'
      '<div id="f" style="float:left;font:10px Ahem">abc '
      '<svg id="b" viewBox="0 0 24 24"></svg></div>',
      width: 600,
    );
    expect(
      doc.layout.borderBoxInDocument(doc.byId('ib')).width,
      lessThanOrEqualTo(1),
    );
    expect(
      doc.layout.borderBoxInDocument(doc.byId('a')).width,
      lessThanOrEqualTo(1),
    );
    // The float is as wide as its text and the space after it, and the svg
    // as wide as the float.
    expect(doc.layout.borderBoxInDocument(doc.byId('f')).width, 40);
    expect(doc.layout.borderBoxInDocument(doc.byId('b')).width, 40);
  });
}
