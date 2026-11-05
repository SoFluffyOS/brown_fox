import 'package:fluffy_markdown/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  test('without raw HTML, tags and HTML blocks read as text', () {
    expect(
      markdownBody('<div>\n*hi* <b>there</b>\n</div>\n', rawHtml: false),
      '<p>&lt;div&gt; <em>hi</em> &lt;b&gt;there&lt;/b&gt; &lt;/div&gt;</p>',
    );
  });

  test('without raw HTML, autolinks and code stay', () {
    expect(
      markdownBody('<https://a.b> `<i>`\n', rawHtml: false),
      '<p><a href="https://a.b">https://a.b</a> <code>&lt;i&gt;</code></p>',
    );
  });
}
