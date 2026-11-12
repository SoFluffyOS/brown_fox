import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A grid item with an aspect ratio that is stretched down its area but not
/// across takes its width from the area's height through the ratio, as
/// Chrome lays it out (checked with tool/geometry.sh, probe page t840).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('justify-self start, end and center in a fixed row', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:100px 1fr;'
      'grid-template-rows:80px"><div id="a" style="aspect-ratio:1;'
      'justify-self:start"></div><div id="b" style="aspect-ratio:2;'
      'justify-self:end"></div></div>'
      '<div style="display:grid;width:300px;grid-template-columns:200px 1fr;'
      'grid-template-rows:60px"><div id="c" style="aspect-ratio:2;'
      'justify-self:center"></div><div id="d" style="aspect-ratio:1;'
      'justify-self:start;padding:5px"></div></div>',
    );
    expect(page.boxOf('a').width, 80);
    expect(page.boxOf('a').height, 80);
    expect(page.boxOf('b').x, 140);
    expect(page.boxOf('b').width, 160);
    expect(page.boxOf('c').x, 40);
    expect(page.boxOf('c').width, 120);
    expect(page.boxOf('d').width, 60);
    expect(page.boxOf('d').height, 60);
  });

  test('max-width limits it, and its height follows', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:200px 1fr;'
      'grid-template-rows:60px"><div id="a" style="aspect-ratio:1;'
      'justify-self:start;align-self:start"></div><div id="b" style="'
      'aspect-ratio:1;justify-self:start;max-width:30px"></div></div>',
    );
    expect(page.boxOf('a').width, 0);
    expect(page.boxOf('a').height, 0);
    expect(page.boxOf('b').width, 30);
    expect(page.boxOf('b').height, 30);
  });

  test('an auto row another item sizes', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:200px 1fr">'
      '<div id="a" style="aspect-ratio:1;justify-self:start"></div>'
      '<div style="height:50px"></div></div>',
    );
    expect(page.boxOf('a').width, 50);
    expect(page.boxOf('a').height, 50);
  });
}
