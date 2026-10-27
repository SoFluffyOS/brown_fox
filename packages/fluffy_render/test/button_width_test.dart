import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A button is as wide as its content when its width is auto, whatever its
/// display, as Chrome sizes it (checked with tool/line_probe.sh, page
/// buttons, rows e30 to e56).
void main() {
  const font = 'font:10px/10px Ahem;padding:0;border:0';

  test('a block button is as wide as its text', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;$font">xxx</button>',
    );
    expect(doc.boxOf('b').width, 30);
  });

  test('a block button with nothing in it is as wide as its box edges', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;font:10px/10px Ahem;'
      'padding:0 5px;border:2px solid"></button>',
    );
    expect(doc.boxOf('b').width, 14);
  });

  test('its padding and border count on top of the text', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;font:10px/10px Ahem;'
      'padding:6px 20px;border:3px solid">xxx</button>',
    );
    expect(doc.boxOf('b').width, 76);
  });

  test('auto margins centre it', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;margin:0 auto;$font">xxx</button>',
    );
    expect(doc.boxOf('b').x, 185);
  });

  test('a width, a percentage and a minimum width still apply', () {
    final doc = layoutHtml(
      '<button id="a" style="display:block;width:100px;$font">xxx</button>'
      '<button id="b" style="display:block;width:50%;$font">xxx</button>'
      '<button id="c" style="display:block;min-width:200px;$font">xxx</button>',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 200);
    expect(doc.boxOf('c').width, 200);
  });

  test('a margin does not widen it', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;margin-left:30px;$font">xxx</button>',
    );
    expect(doc.boxOf('b').width, 30);
  });

  test(
    'flex, grid, list-item and flow-root buttons are as wide as their text',
    () {
      final doc = layoutHtml(
        '<button id="a" style="display:flex;$font">xxx</button>'
        '<button id="b" style="display:grid;$font">xxx</button>'
        '<button id="c" style="display:list-item;$font">xxx</button>'
        '<button id="d" style="display:flow-root;$font">xxx</button>',
      );
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(doc.boxOf(id).width, 30, reason: id);
      }
    },
  );

  test('block content inside it adds nothing to its width', () {
    final doc = layoutHtml(
      '<button id="b" style="display:block;$font">'
      '<span id="s" style="display:block;height:10px"></span></button>',
    );
    expect(doc.boxOf('b').width, 0);
    expect(doc.boxOf('s').width, 0);
  });

  test('a block that is not a button still fills the line', () {
    final doc = layoutHtml(
      '<summary id="b" style="display:block;$font">xxx</summary>',
    );
    expect(doc.boxOf('b').width, 400);
  });
}
