import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'form_builder.dart';

void main() {
  test('writes and reads what is in a form', () {
    const data = {
      'person.name': ['Ada & "Bob" <x>'],
      'person.story': ['One\nTwo\tthree 日本 🦊'],
      'pets': ['cat', 'fox'],
      'empty': <String>[],
    };
    final text = Xfdf.encode(data);
    expect(text, contains('<field name="person">\n<field name="name">'));
    expect(Xfdf.decode(text), data);
  });

  test('reads what other programs write', () {
    expect(
      Xfdf.decode('''
<?xml version="1.0"?>
<!-- <field name="no"><value>no</value></field> -->
<x:xfdf xmlns:x='http://ns.adobe.com/xfdf/'>
  <x:f href="form.pdf"/>
  <x:fields>
    <x:field name='a > b'><x:value>1 &#x3c; &#50; &unknown;</x:value></x:field>
    <x:field name="c"><x:value/></x:field>
    <x:field name="d"/>
    <x:field name="e"><x:value><![CDATA[<b>&amp;]]></x:value>
      <x:value-richtext><p>rich</p></x:value-richtext></x:field>
  </x:fields>
</x:xfdf>'''),
      {
        'a > b': ['1 < 2 &unknown;'],
        'c': <String>[],
        'e': ['<b>&amp;'],
      },
    );
    expect(() => Xfdf.decode('<html></html>'), throwsFormatException);
    expect(() => Xfdf.decode(''), throwsFormatException);
  });

  test('moves what was filled in to another copy', () async {
    final one = await PdfDocument.open(PdfSourceRef.bytes(formPdf()));
    addTearDown(one.close);
    final two = await PdfDocument.open(PdfSourceRef.bytes(formPdf()));
    addTearDown(two.close);
    await one.fillForm({
      'person.name': ['Ada'],
      'country': ['jp'],
      'pets': ['cat', 'fox'],
    });
    await two.fillForm(Xfdf.decode(Xfdf.encode(await one.formData())));
    expect(await two.formData(), await one.formData());
  });
}
