import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart' as harness;
import 'package:flutter_test/flutter_test.dart';

FluffyDocument layoutHtml(String html, {String css = '', double width = 800}) =>
    harness.layoutHtml('<!doctype html>$html', css: css, width: width);

void main() {
  const item = '.item { display: block; height: 10px; width: 50px }';

  test('a condition is judged against the container, not the viewport', () {
    final doc = layoutHtml(
      '<div class="wrap"><div class="item" id="i"></div></div>',
      css:
          '$item .wrap { container-type: inline-size; width: 300px } '
          '@container (min-width: 400px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 50);
  });

  test('a wide container passes where the viewport is narrow', () {
    final doc = layoutHtml(
      '<div class="wrap"><div class="item" id="i"></div></div>',
      css:
          '$item .wrap { container-type: inline-size; width: 500px } '
          '@container (min-width: 400px) { .item { width: 111px } }',
      width: 300,
    );
    expect(doc.boxOf('i').width, 111);
  });

  test('the content box of the container is what counts', () {
    final doc = layoutHtml(
      '<div class="wrap"><div class="item" id="i"></div></div>',
      css:
          '$item .wrap { container-type: inline-size; width: 500px; box-sizing: border-box; '
          'padding: 0 60px } '
          '@container (min-width: 400px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 50);
  });

  test('a named query reaches only a container with that name', () {
    final doc = layoutHtml(
      '<div class="wrap card"><div class="inner"><div class="item" id="i">'
      '</div></div></div>',
      css:
          '$item .card { container: card / inline-size; width: 500px } '
          '.inner { container-type: inline-size; width: 100px } '
          '@container card (min-width: 400px) { .item { width: 111px } } '
          '@container (min-width: 400px) { .item { height: 22px } }',
    );
    expect(doc.boxOf('i').width, 111);
    expect(doc.boxOf('i').height, 10);
  });

  test('an element outside any container matches no query', () {
    final doc = layoutHtml(
      '<div class="item" id="i"></div>',
      css: '$item @container (min-width: 1px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 50);
  });

  test('queries follow a container that resizes with the viewport', () {
    final doc = layoutHtml(
      '<div class="wrap"><div class="item" id="i"></div></div>',
      css:
          '$item .wrap { container-type: inline-size } '
          '@container (min-width: 500px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 111);
    doc.pump(300, 600);
    expect(doc.boxOf('i').width, 50);
    doc.pump(900, 600);
    expect(doc.boxOf('i').width, 111);
  });

  test('height conditions need a size container', () {
    final doc = layoutHtml(
      '<div class="a"><div class="item" id="i"></div></div>'
      '<div class="b"><div class="item" id="j"></div></div>',
      css:
          '$item .a { container-type: size; height: 200px } '
          '.b { container-type: inline-size; height: 200px } '
          '@container (min-height: 150px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 111);
    expect(doc.boxOf('j').width, 50);
  });

  test('a style change that resizes a container restyles its subtree', () {
    final doc = layoutHtml(
      '<div class="wrap" id="w"><div class="item" id="i"></div></div>',
      css:
          '$item .wrap { container-type: inline-size; width: 300px } '
          '.wide { width: 600px } '
          '@container (min-width: 400px) { .item { width: 111px } }',
    );
    expect(doc.boxOf('i').width, 50);
    final wrap = doc.byId('w');
    doc.arena.setAttribute(wrap, Atoms.classAttr, 'wrap wide');
    doc.pump(800, 600);
    expect(doc.boxOf('i').width, 111);
  });

  test('cqi lengths are a share of the container, not the viewport', () {
    final doc = layoutHtml(
      '<div class="wrap"><div class="item" id="i"></div></div>',
      css:
          '.wrap { container-type: inline-size; width: 400px } '
          '.item { height: 10px; width: 25cqi }',
    );
    expect(doc.boxOf('i').width, 100);
  });

  test('a custom property built from cqi resolves at each use', () {
    final doc = layoutHtml(
      '<div class="a" id="a"><div class="item" id="i"></div></div>'
      '<div class="a b"><div class="item" id="j"></div></div>',
      css:
          '.a { --px: calc(100cqi / 100); container-type: inline-size; '
          'width: 200px } '
          '.b { width: 500px } '
          '.item { height: 10px; width: calc(20 * var(--px)) }',
    );
    expect(doc.boxOf('i').width, 40);
    expect(doc.boxOf('j').width, 100);
  });

  test('cq units without a container measure the viewport', () {
    final doc = layoutHtml(
      '<div class="item" id="i"></div>',
      css: '.item { height: 10px; width: 10cqw }',
    );
    expect(doc.boxOf('i').width, 80);
  });

  test('cqi follows a container that resizes', () {
    final doc = layoutHtml(
      '<div class="wrap" id="w"><div class="item" id="i"></div></div>',
      css:
          '.wrap { container-type: inline-size; width: 200px } '
          '.wide { width: 400px } '
          '.item { height: 10px; width: 50cqi }',
    );
    expect(doc.boxOf('i').width, 100);
    doc.arena.setAttribute(doc.byId('w'), Atoms.classAttr, 'wrap wide');
    doc.pump(800, 600);
    expect(doc.boxOf('i').width, 200);
  });
}
