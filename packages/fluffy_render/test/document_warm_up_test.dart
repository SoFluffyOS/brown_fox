import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _style =
    'p { margin: 0 0 4px } blockquote { border-left: 2px solid #999 } '
    'table { border-collapse: collapse } td, th { border: 1px solid #999 }';

const _textStyle = TextStyle(
  fontSize: 10,
  height: 2,
  color: Color(0xFF000000),
);

const _markdown = MarkdownFormat();

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: DefaultTextStyle(
      style: _textStyle,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('the first view of the kinds of elements a warm-up built '
      'makes none of their styles', (tester) async {
    DocumentWarmUp.run(
      html:
          '# Title\n\nSome *text* and `code`.\n\n> A quote\n\n'
          '| a | b |\n| --- | --- |\n| 1 | 2 |\n\n- one\n- two\n',
      format: _markdown,
      styleSheet: _style,
      textStyle: _textStyle,
      width: 400,
    );
    final styles = HtmlDocumentView.sharedStyles.length;

    await tester.pumpWidget(
      _host(
        const HtmlDocumentView(
          html:
              '# Other\n\nMore *words* and `x`.\n\n> Another\n\n'
              '| c | d |\n| --- | --- |\n| 3 | 4 |\n\n- three\n- four\n',
          format: _markdown,
          styleSheet: _style,
        ),
      ),
    );

    expect(HtmlDocumentView.sharedStyles.length, styles);
  });
}
