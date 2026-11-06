import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// Character references decode as the HTML tokenizer reads them in Chrome.
void main() {
  test('every named reference of HTML decodes, not only a common few', () {
    expect(decodeHtmlEntities('Fricass&eacute;e'), 'Fricassée');
    expect(decodeHtmlEntities('&uuml;&ntilde;&Agrave;&szlig;'), 'üñÀß');
    expect(decodeHtmlEntities('&alpha;&rarr;&hearts;&nbsp;'), 'α→♥ ');
    expect(
      decodeHtmlEntities('&CounterClockwiseContourIntegral;'),
      '∳',
    );
    expect(decodeHtmlEntities('&NotEqualTilde;'), '≂̸');
  });

  test('a legacy reference decodes without its semicolon in text', () {
    expect(decodeHtmlEntities('&copy 2024'), '© 2024');
    expect(decodeHtmlEntities('caf&eacute'), 'café');
    expect(decodeHtmlEntities('&notit;'), '¬it;');
    expect(decodeHtmlEntities('&amp'), '&');
    expect(decodeHtmlEntities('&hearts 1'), '&hearts 1');
  });

  test('in an attribute a legacy reference before = or a letter stays as '
      'written', () {
    expect(
      decodeHtmlEntities('?a=1&copy=2&not;x', inAttribute: true),
      '?a=1&copy=2¬x',
    );
    expect(decodeHtmlEntities('&notit', inAttribute: true), '&notit');
    expect(decodeHtmlEntities('&copy 1', inAttribute: true), '© 1');
  });

  test('numeric references decode as the tokenizer maps them', () {
    expect(decodeHtmlEntities('&#169;&#xA9;&#XA9;'), '©©©');
    expect(decodeHtmlEntities('&#169 x'), '© x');
    expect(decodeHtmlEntities('&#150;&#x80;'), '–€');
    expect(decodeHtmlEntities('&#0;&#xD800;&#x110000;'), '�' * 3);
    expect(decodeHtmlEntities('&#;&#x;'), '&#;&#x;');
  });
}
