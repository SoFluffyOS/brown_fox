import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// A line may wrap after the space before an Arabic comma, as in Chrome, by
// a mark written after that space. Beside a float, where a line's end is
// written as a line separator, the separator went in at the mark and left
// the space a line of its own: this paragraph of the Arabic Wikipedia's
// coffee article, beside a figure, was 11 lines where Chrome sets 10, and
// its Latin species names 3 lines where Chrome sets 2. Chrome's sizes were
// measured on this page with the fonts this recording names.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a line beside a float that wraps after a space before a comma '
      'ends at that space', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    final document = FluffyDocument(fonts: resolver..documentLang = 'ar')
      ..loadString(
        '<!doctype html><html lang="ar" dir="rtl"><head><meta charset=utf-8><st'
        'yle>body{margin:0} .w{width:752px;font:16px/26px sans-serif} p{margin:'
        '0} .fl{display:table;float:left;clear:left;width:259px;height:288.3px;'
        'margin:8px 0 20.8px 22.4px;border:1px solid #ccc;box-sizing:border-box'
        '}</style></head><body><div class=w><div class=fl></div><div style="hei'
        'ght:100.48px"></div><p id="mwdw">يتم إنتاج ثمار البن التي تحتوي على حب'
        'وب القهوة عن طريق عدة أنواع من الشجيرات <a rel="mw:WikiLink" href="htt'
        'ps://ar.wikipedia.org/wiki/دائم_الخضرة" title="دائم الخضرة" id="mweA">'
        'دائمة الخضرة</a> الموجودة ب<i id="mweQ">شجر البن</i>. والنوعان الأكثر '
        'شيوعاً هما <i id="mweg"><a rel="mw:WikiLink" href="https://ar.wikipedi'
        'a.org/wiki/كافيا_كانيفورا?action=edit&amp;redlink=1" title="كافيا كاني'
        'فورا (الصفحة غير موجودة)" class="new" typeof="mw:LocalizedAttrs" id="m'
        'wew" data-mw-i18n=\'{"title":{"lang":"x-page","key":"red-link-title","'
        'params":["كافيا كانيفورا"]}}\'>كافيا كانيفورا</a></i> (المعروفة أيضاً '
        'باسم <i id="mwfA">كافيا روبوستا)، <a rel="mw:WikiLink" href="https://a'
        'r.wikipedia.org/wiki/قهوة_عربية" title="قهوة عربية" id="mwfQ">وكافيا ا'
        'رابيكا</a>؛</i> أما أقل الأنواع شيوعاً فهي <i id="mwfg">liberica ،exce'
        'lsa ،stenophylla ،mauritiana ،racemosa.</i> حيث يتم زراعتهم غالباً في '
        '<a rel="mw:WikiLink" href="https://ar.wikipedia.org/wiki/أمريكا_اللاتي'
        'نية" title="أمريكا اللاتينية" id="mwfw">أمريكا اللاتينية</a>، <a rel="'
        'mw:WikiLink" href="https://ar.wikipedia.org/wiki/جنوب_شرق_آسيا" title='
        '"جنوب شرق آسيا" id="mwgA">جنوب شرق آسيا</a>، <a rel="mw:WikiLink" href'
        '="https://ar.wikipedia.org/wiki/إفريقيا" title="إفريقيا" id="mwgQ">وإف'
        'ريقيا.</a> وبمجرد نضوجها، يتم قطف حبوب القهوة، وتجهيزها، وتجفيفها. ثم '
        'يتم تحميص البذور، قبل مرورها بعدة تغيرات فيزيائية وكيميائية. حيث يتم ا'
        'لتحميص بدرجات متفاوتة، اعتماداً على النكهة المطلوبة. ثم يتم <a rel="mw'
        ':WikiLink" href="https://ar.wikipedia.org/wiki/طحن_(توضيح)" title="طحن'
        ' (توضيح)" class="mw-disambig" id="mwgg">طحنها</a> وغليها لعمل القهوة. '
        'حيث يمكن إعدادها وتقديمها بطرق متنوعة.</p></div></body></html>',
      )
      ..pump(1280, 800);
    addTearDown(document.dispose);
    final rects = ClientRects(document.layout);
    double height(String id) =>
        rects.offsetBox(document.byId(id))?.height ?? -1;
    expect(height('mwdw'), 260);
    expect(height('mwfg'), 43);
  });
}
