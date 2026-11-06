import 'package:fluffy_render/fluffy_render.dart';

/// What fontconfig prints on a Linux desktop with Liberation, DejaVu, Noto
/// and Ubuntu, cut down to the faces and characters the tests ask about.
const String fixtureFaces =
    '/f/LiberationSans-Regular.ttf\t0\tLiberation Sans\t80\t0\t20-7e a0-36f 2190-2195 2660\n'
    '/f/LiberationSans-Bold.ttf\t0\tLiberation Sans\t200\t0\t20-7e a0-36f 2190-2195 2660\n'
    '/f/LiberationSerif-Regular.ttf\t0\tLiberation Serif\t80\t0\t20-7e a0-36f\n'
    '/f/DejaVuSans.ttf\t0\tDejaVu Sans\t80\t0\t20-7e a0-525 531-556 627-64a 10a0-10ff 2190-21ff 2600-27bf 1f600-1f64f\n'
    '/f/DejaVuSans-Bold.ttf\t0\tDejaVu Sans\t200\t0\t20-7e a0-525 531-556 627-64a 10a0-10ff 2190-21ff 2600-27bf\n'
    '/f/DejaVuSansMono.ttf\t0\tDejaVu Sans Mono\t80\t0\t20-7e a0-17f\n'
    '/f/NotoSans-Regular.ttf\t0\tNoto Sans\t80\t0\t20-7e a0-17f\n'
    '/f/NotoSansArabic-Regular.ttf\t0\tNoto Sans Arabic\t80\t0\t20 600-6ff\n'
    '/f/NotoSansGeorgian-Regular.ttf\t0\tNoto Sans Georgian\t80\t0\t20 10a0-10ff\n'
    '/f/NotoSansArmenian-Regular.ttf\t0\tNoto Sans Armenian\t80\t0\t20 531-58f\n'
    '/f/NotoColorEmoji.ttf\t0\tNoto Color Emoji\t80\t0\t20 2600-2604 1f600-1f64f\n'
    '/f/NotoSansMongolian-Regular.ttf\t0\tNoto Sans Mongolian\t80\t0\t20 1800-18aa 3001-3002 300a-300f\n'
    '/f/NotoSansCJK-Regular.ttc\t0\tNoto Sans CJK JP,Noto Sans CJK\t80\t0\t20-7e 2713 3000-30ff 4e00-9fff\n'
    '/f/NotoSansCJK-Regular.ttc\t2\tNoto Sans CJK SC\t80\t0\t20-7e 2713 3000-30ff 4e00-9fff\n'
    '/f/NotoSansCJK-Bold.ttc\t0\tNoto Sans CJK JP,Noto Sans CJK\t200\t0\t20-7e 2713 3000-30ff 4e00-9fff\n'
    '/f/NotoSerifCJK-Regular.ttc\t0\tNoto Serif CJK JP\t80\t0\t20-7e 4e00-9fff\n'
    '/f/Ubuntu[wdth,wght].ttf\t0\tUbuntu\t[0 205]\t0\t20-7e a0-24f\n'
    '/f/Ubuntu[wdth,wght].ttf\t0\tUbuntu\t80\t0\t20-7e a0-24f\n'
    '/f/Ubuntu[wdth,wght].ttf\t327680\tUbuntu\t200\t0\t20-7e a0-24f\n';

String _order(List<String> files) => [
  for (final file in files) '/f/$file\t0\n',
].join();

/// The orders fontconfig sorts the faces in for English, Arabic, Japanese
/// and emoji text: each language's own fonts first.
final Map<String, String> fixtureSorts = {
  'en-us': _order([
    'NotoSans-Regular.ttf',
    'NotoSansArabic-Regular.ttf',
    'NotoSansArmenian-Regular.ttf',
    'NotoSansGeorgian-Regular.ttf',
    'DejaVuSans.ttf',
    'NotoSansMongolian-Regular.ttf',
    'NotoSansCJK-Regular.ttc',
    'NotoColorEmoji.ttf',
    'LiberationSans-Regular.ttf',
  ]),
  'ar': _order([
    'NotoSansArabic-Regular.ttf',
    'DejaVuSans.ttf',
    'NotoSans-Regular.ttf',
    'NotoSansArmenian-Regular.ttf',
    'NotoSansGeorgian-Regular.ttf',
    'NotoColorEmoji.ttf',
  ]),
  'und-zsye': _order(['NotoColorEmoji.ttf', 'DejaVuSans.ttf']),
};

final Map<String, String> fixtureMatches = {
  'monospace': '/f/DejaVuSansMono.ttf\t0\n',
  'sans': '/f/NotoSans-Regular.ttf\t0\n',
  'emoji': '/f/NotoColorEmoji.ttf\t0\n',
  'serif:lang=ja:charset=4e00': '/f/NotoSerifCJK-Regular.ttc\t0\n',
  'sans-serif:lang=ja:charset=4e00': '/f/NotoSansCJK-Regular.ttc\t0\n',
  ':lang=ja:charset=4e00': '/f/NotoSansCJK-Regular.ttc\t0\n',
};

/// A fresh snapshot of the fixture.
FontconfigSnapshot fixtureSnapshot() => FontconfigSnapshot(
  faces: fixtureFaces,
  sorts: Map.of(fixtureSorts),
  matches: Map.of(fixtureMatches),
);
