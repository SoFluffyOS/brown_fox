import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  bool quirks(String html) => parseHtml(html).$2.quirksMode;

  test('a page without a doctype is in quirks mode', () {
    expect(quirks('<p>hi</p>'), isTrue);
    expect(quirks('<html lang="en"><body>x</body></html>'), isTrue);
  });

  test('comments before the doctype leave it in charge', () {
    expect(quirks('<!--\nDNAM BRANDS\n-->\n<!doctype html><p>hi</p>'), isFalse);
    expect(quirks('<!-- a --><!-- b --><p>hi</p>'), isTrue);
  });

  test('a byte order mark before the doctype is no part of the page', () {
    expect(quirks('\uFEFF<!doctype html><p>hi</p>'), isFalse);
  });

  test('the html doctype is standards mode in any case', () {
    expect(quirks('<!DOCTYPE html><p>hi</p>'), isFalse);
    expect(quirks('<!doctype HTML><p>hi</p>'), isFalse);
  });

  test('legacy public doctypes are quirks, strict ones are not', () {
    expect(
      quirks(
        '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01 Transitional//EN">x',
      ),
      isTrue,
    );
    expect(
      quirks(
        '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01 Transitional//EN" '
        '"http://www.w3.org/TR/html4/loose.dtd">x',
      ),
      isFalse,
    );
    expect(
      quirks('<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 3.2 Final//EN">x'),
      isTrue,
    );
    expect(
      quirks(
        '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" '
        '"http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">x',
      ),
      isFalse,
    );
  });
}
