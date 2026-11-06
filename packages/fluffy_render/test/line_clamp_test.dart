import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'body{margin:0;font:16px/20px x;width:300px}'
    '.c{display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2;'
    'overflow:hidden}'
    'p{margin:0}';
const _long =
    'One two three four five six seven eight nine ten eleven twelve '
    'thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty';

double _height(String body, {bool standards = true}) {
  final doctype = switch (standards) {
    true => '<!doctype html>',
    false => '',
  };
  final page = layoutHtml(
    '$doctype<style>$_css</style>$body',
    resetBody: false,
  );
  return page.boxOf('t').height;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a vertical -webkit-box ends after the lines it is clamped to', () {
    expect(_height('<div id=t class=c>$_long</div>'), 40);
    expect(_height('<div id=t class=c>Short</div>'), 20);
    expect(
      _height(
        '<div id=t class=c style="padding:5px;border:1px solid">$_long</div>',
      ),
      52,
    );
    expect(
      _height('<div id=t class=c style="max-height:30px">$_long</div>'),
      30,
    );
    expect(_height('<div id=t class=c style="height:100px">$_long</div>'), 100);
    expect(_height('<div id=t class=c>$_long</div>', standards: false), 40);
  });

  test('only a vertical -webkit-box is clamped, clipping or not', () {
    expect(
      _height(
        '<div id=t style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-line-clamp:2">$_long</div>',
      ),
      40,
    );
    expect(
      _height(
        '<div id=t style="-webkit-line-clamp:2;overflow:hidden">$_long</div>',
      ),
      greaterThan(40),
    );
  });

  test('lines of the blocks in its flow count, and the block holding the '
      'last one ends after it', () {
    expect(
      _height(
        '<div id=t class=c><p style="margin:10px 0">Short.</p>'
        '<p style="margin:10px 0">$_long</p><p>three</p></div>',
      ),
      60,
    );
    expect(
      _height(
        '<div id=t class=c style="padding-bottom:7px">'
        '<p style="padding-bottom:5px;margin-bottom:3px">a</p>'
        '<p style="padding-bottom:5px;margin-bottom:3px">b</p><p>c</p></div>',
      ),
      60,
    );
  });

  test('boxes with a formatting context of their own and floats keep their '
      'lines to themselves', () {
    expect(
      _height(
        '<div id=t class=c><div>one</div><div style="overflow:hidden">two</div>'
        '<div>three</div><div>four</div></div>',
      ),
      60,
    );
    expect(
      _height(
        '<div id=t class=c><div>one</div><div style="display:flex">flex</div>'
        '<div>three</div></div>',
      ),
      60,
    );
    expect(
      _height(
        '<div id=t class=c><div style="float:left;height:100px">fl</div>'
        '<div>one</div><div>two</div><div>three</div></div>',
      ),
      40,
    );
    expect(
      _height(
        '<div id=t class=c>one <span style="display:inline-block">two<br>two'
        '</span><br>three<br>four</div>',
      ),
      60,
    );
    expect(
      _height(
        '<div id=t class=c><div class=c style="-webkit-line-clamp:3">'
        '1<br>2<br>3<br>4</div><div>x</div></div>',
      ),
      80,
    );
  });

  test('the last line kept ends where it breaks unclamped and is followed '
      'by an ellipsis in the block style, unless nothing is cut', () {
    LaidParagraph laid(String body) {
      final page = layoutHtml(
        '<!doctype html><style>$_css</style>$body',
        resetBody: false,
      );
      final engine = page.layout;
      final runs = engine.store.runs[page.byId('t')] ?? const <InlineRun>[];
      return engine.inline.paragraphFor(runs.single) as LaidParagraph;
    }

    final cut = laid('<div id=t class=c>$_long</div>');
    expect(cut.numberOfLines, 2);
    expect(cut.script.endsClamped, isTrue);
    final first = cut.getLineBoundary(const TextPosition(offset: 0));
    final second = cut.getLineBoundary(TextPosition(offset: first.end));
    final endsWord =
        _long.codeUnitAt(second.end - 1) == 0x20 ||
        _long.codeUnitAt(second.end) == 0x20;
    expect(endsWord, isTrue);
    expect(laid('<div id=t class=c>Short</div>').script.endsClamped, isFalse);
  });

  test('a last line kept that shows all its text ends in an ellipsis when '
      'any box follows it in the clamped box', () {
    bool ends(String body) {
      final page = layoutHtml(
        '<!doctype html><style>$_css</style>$body',
        resetBody: false,
      );
      final engine = page.layout;
      final runs = engine.store.runs[page.byId('p')] ?? const <InlineRun>[];
      final laid = engine.inline.paragraphFor(runs.single) as LaidParagraph;
      return laid.script.endsClamped;
    }

    expect(
      ends('<div class=c><p>One</p><p id=p>Two</p><p>x</p></div>'),
      isTrue,
    );
    expect(
      ends('<div class=c><p>One</p><p id=p>Two</p><div></div></div>'),
      isTrue,
    );
    expect(ends('<div class=c><p>One</p><p id=p>Two</p></div>'), isFalse);
  });
}
