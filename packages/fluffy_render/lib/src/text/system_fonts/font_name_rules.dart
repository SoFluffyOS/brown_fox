/// The rules Chrome follows on Linux before it takes a font fontconfig
/// offers for a name the system lacks.
abstract final class FontNameRules {
  /// The class of fonts that stand for one another, by lower-case name, as
  /// Skia's fontconfig port lists them: a missing font is replaced only by
  /// one of its own class, so `Arial` gets Liberation Sans and `Verdana`
  /// nothing.
  static int? equivalenceOf(String lowerName) => _classes[lowerName];

  /// Every name of every class.
  static Iterable<String> get names => _classes.keys;

  /// The names of [equivalence], in the order they are tried.
  static List<String> namesOf(int equivalence) => [
    for (final MapEntry(:key, :value) in _classes.entries)
      if (value == equivalence) key,
  ];

  /// The name Blink tries when the font [lowerName] names is missing, as it
  /// tries Arial for Helvetica.
  static String? alternateOf(String lowerName) => switch (lowerName) {
    'helvetica' => 'arial',
    'arial' => 'helvetica',
    'times' => 'times new roman',
    'times new roman' => 'times',
    'courier' => 'courier new',
    'courier new' => 'courier',
    _ => null,
  };

  static const int _sans = 1;
  static const int _serif = 2;
  static const int _mono = 3;
  static const int _symbol = 4;
  static const int _pGothic = 5;
  static const int _gothic = 6;
  static const int _pMincho = 7;
  static const int _mincho = 8;
  static const int _simSun = 9;
  static const int _nSimSun = 10;
  static const int _simHei = 11;
  static const int _pMingLiU = 12;
  static const int _mingLiU = 13;
  static const int _pMingLiUHk = 14;
  static const int _mingLiUHk = 15;
  static const int _cambria = 16;
  static const int _calibri = 17;

  static const Map<String, int> _classes = {
    'arial': _sans,
    'arimo': _sans,
    'liberation sans': _sans,
    'times new roman': _serif,
    'tinos': _serif,
    'liberation serif': _serif,
    'courier new': _mono,
    'cousine': _mono,
    'liberation mono': _mono,
    'symbol': _symbol,
    'symbol neu': _symbol,
    'ms pgothic': _pGothic,
    'ｍｓ ｐゴシック': _pGothic,
    'noto sans cjk jp': _pGothic,
    'ipapgothic': _pGothic,
    'motoyag04gothic': _pGothic,
    'ms gothic': _gothic,
    'ｍｓ ゴシック': _gothic,
    'noto sans mono cjk jp': _gothic,
    'ipagothic': _gothic,
    'motoyag04gothicmono': _gothic,
    'ms pmincho': _pMincho,
    'ｍｓ ｐ明朝': _pMincho,
    'noto serif cjk jp': _pMincho,
    'ipapmincho': _pMincho,
    'motoyag04mincho': _pMincho,
    'ms mincho': _mincho,
    'ｍｓ 明朝': _mincho,
    'ipamincho': _mincho,
    'motoyag04minchomono': _mincho,
    'simsun': _simSun,
    '宋体': _simSun,
    'noto serif cjk sc': _simSun,
    'msung gb18030': _simSun,
    'song asc': _simSun,
    'nsimsun': _nSimSun,
    '新宋体': _nSimSun,
    'n song asc': _nSimSun,
    'simhei': _simHei,
    '黑体': _simHei,
    'noto sans cjk sc': _simHei,
    'myingheigb18030': _simHei,
    'myingheib5hk': _simHei,
    'pmingliu': _pMingLiU,
    '新細明體': _pMingLiU,
    'noto serif cjk tc': _pMingLiU,
    'msung b5hk': _pMingLiU,
    'mingliu': _mingLiU,
    '細明體': _mingLiU,
    'pmingliu_hkscs': _pMingLiUHk,
    '新細明體_hkscs': _pMingLiUHk,
    'noto serif cjk hk': _pMingLiUHk,
    'mingliu_hkscs': _mingLiUHk,
    '細明體_hkscs': _mingLiUHk,
    'cambria': _cambria,
    'caladea': _cambria,
    'calibri': _calibri,
    'carlito': _calibri,
  };
}
