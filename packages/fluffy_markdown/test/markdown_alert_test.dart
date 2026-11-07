import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

/// The HTML [markdown] makes with the title's icon left out, which every
/// alert writes alike.
String _withoutIcons(String markdown) =>
    MarkdownHtml.of(markdown).replaceAllMapped(
      RegExp(r'<svg class="octicon octicon-([a-z-]+)[^]*?</svg>'),
      (match) => '[${match[1]}]',
    );

String _alert(String type, String icon, String title, String content) =>
    '<div class="markdown-alert markdown-alert-$type">'
    '<p class="markdown-alert-title">[$icon]$title</p>\n'
    '$content</div>';

void main() {
  test('each of GitHub\'s five alerts is a titled box with its octicon, '
      'and the quote\'s text without the marker', () {
    for (final (marker, type, icon, title) in [
      ('NOTE', 'note', 'info', 'Note'),
      ('TIP', 'tip', 'light-bulb', 'Tip'),
      ('IMPORTANT', 'important', 'report', 'Important'),
      ('WARNING', 'warning', 'alert', 'Warning'),
      ('CAUTION', 'caution', 'stop', 'Caution'),
    ]) {
      expect(
        _withoutIcons('> [!$marker]\n> Read *this*.\n'),
        _alert(type, icon, title, '<p>Read <em>this</em>.</p>\n'),
      );
    }
  });

  test('the icon is GitHub\'s octicon markup', () {
    expect(
      MarkdownHtml.of('> [!NOTE]\n> a\n'),
      contains(
        '<svg class="octicon octicon-info mr-2" viewbox="0 0 16 16" '
        'version="1.1" width="16" height="16" aria-hidden="true"><path d="M0 8a8',
      ),
    );
  });

  test('the marker reads in any case, with spaces after it', () {
    expect(
      _withoutIcons('> [!tip]  \n> One.\n>\n> Two.\n'),
      _alert('tip', 'light-bulb', 'Tip', '<p>One.</p>\n<p>Two.</p>\n'),
    );
  });

  test('a lazy line goes on the alert\'s paragraph, as in any quote', () {
    expect(
      _withoutIcons('> [!WARNING]\nlazy line\n'),
      _alert('warning', 'alert', 'Warning', '<p>lazy line</p>\n'),
    );
  });

  test('blocks after the marker go in the box', () {
    expect(
      _withoutIcons('> [!NOTE]\n>\n> - item\n'),
      _alert('note', 'info', 'Note', '<ul>\n<li>item</li>\n</ul>\n'),
    );
  });

  test('what GitHub leaves a quote stays one', () {
    for (final markdown in [
      '> [!NOTE]\n',
      '> [!NOTE] text\n> more\n',
      '> [!FOO]\n> text\n',
      '> text\n> [!NOTE]\n',
      '- > [!NOTE]\n  > in a list\n',
      '> > [!NOTE]\n> > nested\n',
    ]) {
      expect(
        MarkdownHtml.of(markdown),
        isNot(contains('markdown-alert')),
        reason: markdown,
      );
      expect(MarkdownHtml.of(markdown), contains('[!'), reason: markdown);
    }
  });

  test('CommonMark alone has no alerts', () {
    expect(
      MarkdownHtml.of('> [!NOTE]\n> text\n', gfm: false),
      '<blockquote>\n<p>[!NOTE]\ntext</p>\n</blockquote>\n',
    );
  });
}
