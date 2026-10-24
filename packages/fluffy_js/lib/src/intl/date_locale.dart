/// How one locale writes dates and times: names, the patterns behind the
/// four date and time styles, and how they join.
///
/// Patterns use the CLDR letters: `y` year, `M` month, `d` day, `E` weekday,
/// `G` era, `h H K k` hour, `m` minute, `s` second, `a` AM/PM, `z` zone name,
/// with `'quoted'` text kept as written.
final class DateLocale {
  const DateLocale({
    required this.months,
    required this.monthsShort,
    required this.weekdays,
    required this.weekdaysShort,
    required this.dateStyles,
    required this.numeric,
    required this.timeFull,
    this.hour12 = false,
    this.timePadded = true,
    this.gluePlain = ', ',
    this.glueLong = ', ',
    this.weekdayJoin = ', ',
    this.weekdayAfter = false,
    this.am = 'AM',
    this.pm = 'PM',
    this.abbreviated,
    this.standaloneMonths,
    this.ampmBefore = false,
    this.cjk = false,
  });

  final List<String> months;
  final List<String> monthsShort;
  final List<String> weekdays;
  final List<String> weekdaysShort;

  /// `full`, `long`, `medium`, `short` date patterns in that order.
  final List<String> dateStyles;

  /// The pattern for `year`, `month`, `day` all numeric.
  final String numeric;

  /// 24-hour or 12-hour `H:mm`-style time with seconds, to derive the others.
  final String timeFull;
  final bool hour12;

  /// Whether 24-hour hours are written with two digits (`09:05`).
  final bool timePadded;

  /// Joins a date and a time for medium and short styles, and for long and
  /// full ones.
  final String gluePlain;
  final String glueLong;
  final String weekdayJoin;
  final bool weekdayAfter;
  final String am;
  final String pm;

  /// Pattern with an abbreviated month name when the medium style is
  /// numeric, as in German and Japanese.
  final String? abbreviated;

  /// Month names used when no day is shown, where the language declines
  /// them differently (Russian `октябрь` against `октября`).
  final List<String>? standaloneMonths;

  /// Whether AM/PM comes before the time, as in Korean.
  final bool ampmBefore;

  /// Whether months are written as a number plus a counter (`10月`).
  final bool cjk;

  static const _monthsEn = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const _monthsEnShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static const _weekdaysEn = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  static const _weekdaysEnShort = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  static const english = DateLocale(
    months: _monthsEn,
    monthsShort: _monthsEnShort,
    weekdays: _weekdaysEn,
    weekdaysShort: _weekdaysEnShort,
    dateStyles: ['EEEE, MMMM d, y', 'MMMM d, y', 'MMM d, y', 'M/d/yy'],
    numeric: 'M/d/y',
    timeFull: 'h:mm:ss a',
    hour12: true,
    glueLong: " 'at' ",
  );

  static const _britain = DateLocale(
    months: _monthsEn,
    monthsShort: [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sept',
      'Oct',
      'Nov',
      'Dec',
    ],
    weekdays: _weekdaysEn,
    weekdaysShort: _weekdaysEnShort,
    dateStyles: ['EEEE, d MMMM y', 'd MMMM y', 'd MMM y', 'dd/MM/y'],
    numeric: 'dd/MM/y',
    timeFull: 'HH:mm:ss',
    glueLong: " 'at' ",
  );

  static const _canada = DateLocale(
    months: _monthsEn,
    monthsShort: _monthsEnShort,
    weekdays: _weekdaysEn,
    weekdaysShort: _weekdaysEnShort,
    dateStyles: ['EEEE, MMMM d, y', 'MMMM d, y', 'MMM d, y', 'y-MM-dd'],
    numeric: 'y-MM-dd',
    timeFull: 'h:mm:ss a',
    hour12: true,
    glueLong: " 'at' ",
    am: 'a.m.',
    pm: 'p.m.',
  );

  static const _australia = DateLocale(
    months: _monthsEn,
    monthsShort: _monthsEnShort,
    weekdays: _weekdaysEn,
    weekdaysShort: _weekdaysEnShort,
    dateStyles: ['EEEE, d MMMM y', 'd MMMM y', 'd MMM y', 'd/M/yy'],
    numeric: 'dd/MM/y',
    timeFull: 'h:mm:ss a',
    hour12: true,
    glueLong: " 'at' ",
    am: 'am',
    pm: 'pm',
  );

  static const _german = DateLocale(
    months: [
      'Januar',
      'Februar',
      'März',
      'April',
      'Mai',
      'Juni',
      'Juli',
      'August',
      'September',
      'Oktober',
      'November',
      'Dezember',
    ],
    monthsShort: [
      'Jan.',
      'Feb.',
      'März',
      'Apr.',
      'Mai',
      'Juni',
      'Juli',
      'Aug.',
      'Sept.',
      'Okt.',
      'Nov.',
      'Dez.',
    ],
    weekdays: [
      'Sonntag',
      'Montag',
      'Dienstag',
      'Mittwoch',
      'Donnerstag',
      'Freitag',
      'Samstag',
    ],
    weekdaysShort: ['So', 'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa'],
    dateStyles: ['EEEE, d. MMMM y', 'd. MMMM y', 'dd.MM.y', 'dd.MM.yy'],
    numeric: 'd.M.y',
    timeFull: 'HH:mm:ss',
    glueLong: " 'um' ",
    abbreviated: 'd. MMM y',
  );

  static const _french = DateLocale(
    months: [
      'janvier',
      'février',
      'mars',
      'avril',
      'mai',
      'juin',
      'juillet',
      'août',
      'septembre',
      'octobre',
      'novembre',
      'décembre',
    ],
    monthsShort: [
      'janv.',
      'févr.',
      'mars',
      'avr.',
      'mai',
      'juin',
      'juil.',
      'août',
      'sept.',
      'oct.',
      'nov.',
      'déc.',
    ],
    weekdays: [
      'dimanche',
      'lundi',
      'mardi',
      'mercredi',
      'jeudi',
      'vendredi',
      'samedi',
    ],
    weekdaysShort: ['dim.', 'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.'],
    dateStyles: ['EEEE d MMMM y', 'd MMMM y', 'd MMM y', 'dd/MM/y'],
    numeric: 'dd/MM/y',
    timeFull: 'HH:mm:ss',
    gluePlain: ' ',
    glueLong: " 'à' ",
    weekdayJoin: ' ',
  );

  static const _spanish = DateLocale(
    months: [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ],
    monthsShort: [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sept',
      'oct',
      'nov',
      'dic',
    ],
    weekdays: [
      'domingo',
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
    ],
    weekdaysShort: ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'],
    dateStyles: [
      "EEEE, d 'de' MMMM 'de' y",
      "d 'de' MMMM 'de' y",
      'd MMM y',
      'd/M/yy',
    ],
    numeric: 'd/M/y',
    timeFull: 'H:mm:ss',
    timePadded: false,
  );

  static const _japanese = DateLocale(
    months: [
      '1月',
      '2月',
      '3月',
      '4月',
      '5月',
      '6月',
      '7月',
      '8月',
      '9月',
      '10月',
      '11月',
      '12月',
    ],
    monthsShort: [
      '1月',
      '2月',
      '3月',
      '4月',
      '5月',
      '6月',
      '7月',
      '8月',
      '9月',
      '10月',
      '11月',
      '12月',
    ],
    weekdays: [
      '日曜日',
      '月曜日',
      '火曜日',
      '水曜日',
      '木曜日',
      '金曜日',
      '土曜日',
    ],
    weekdaysShort: ['日', '月', '火', '水', '木', '金', '土'],
    dateStyles: ['y年M月d日EEEE', 'y年M月d日', 'y/MM/dd', 'y/MM/dd'],
    numeric: 'y/M/d',
    timeFull: 'H:mm:ss',
    timePadded: false,
    gluePlain: ' ',
    glueLong: ' ',
    weekdayJoin: '',
    weekdayAfter: true,
    abbreviated: 'y年M月d日',
    cjk: true,
  );

  static const _italian = DateLocale(
    months: [
      'gennaio',
      'febbraio',
      'marzo',
      'aprile',
      'maggio',
      'giugno',
      'luglio',
      'agosto',
      'settembre',
      'ottobre',
      'novembre',
      'dicembre',
    ],
    monthsShort: [
      'gen',
      'feb',
      'mar',
      'apr',
      'mag',
      'giu',
      'lug',
      'ago',
      'set',
      'ott',
      'nov',
      'dic',
    ],
    weekdays: [
      'domenica',
      'lunedì',
      'martedì',
      'mercoledì',
      'giovedì',
      'venerdì',
      'sabato',
    ],
    weekdaysShort: ['dom', 'lun', 'mar', 'mer', 'gio', 'ven', 'sab'],
    dateStyles: ['EEEE d MMMM y', 'd MMMM y', 'd MMM y', 'dd/MM/yy'],
    numeric: 'dd/MM/y',
    timeFull: 'HH:mm:ss',
    weekdayJoin: ' ',
  );

  static const _portuguese = DateLocale(
    months: [
      'janeiro',
      'fevereiro',
      'março',
      'abril',
      'maio',
      'junho',
      'julho',
      'agosto',
      'setembro',
      'outubro',
      'novembro',
      'dezembro',
    ],
    monthsShort: [
      'jan.',
      'fev.',
      'mar.',
      'abr.',
      'mai.',
      'jun.',
      'jul.',
      'ago.',
      'set.',
      'out.',
      'nov.',
      'dez.',
    ],
    weekdays: [
      'domingo',
      'segunda-feira',
      'terça-feira',
      'quarta-feira',
      'quinta-feira',
      'sexta-feira',
      'sábado',
    ],
    weekdaysShort: ['dom.', 'seg.', 'ter.', 'qua.', 'qui.', 'sex.', 'sáb.'],
    dateStyles: [
      "EEEE, d 'de' MMMM 'de' y",
      "d 'de' MMMM 'de' y",
      "d 'de' MMM 'de' y",
      'dd/MM/y',
    ],
    numeric: 'dd/MM/y',
    timeFull: 'HH:mm:ss',
    glueLong: " 'às' ",
  );

  static const _russian = DateLocale(
    months: [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ],
    standaloneMonths: [
      'январь',
      'февраль',
      'март',
      'апрель',
      'май',
      'июнь',
      'июль',
      'август',
      'сентябрь',
      'октябрь',
      'ноябрь',
      'декабрь',
    ],
    monthsShort: [
      'янв.',
      'февр.',
      'мар.',
      'апр.',
      'мая',
      'июн.',
      'июл.',
      'авг.',
      'сент.',
      'окт.',
      'нояб.',
      'дек.',
    ],
    weekdays: [
      'воскресенье',
      'понедельник',
      'вторник',
      'среда',
      'четверг',
      'пятница',
      'суббота',
    ],
    weekdaysShort: ['вс', 'пн', 'вт', 'ср', 'чт', 'пт', 'сб'],
    dateStyles: [
      "EEEE, d MMMM y 'г'.",
      "d MMMM y 'г'.",
      "d MMM y 'г'.",
      'dd.MM.y',
    ],
    numeric: 'dd.MM.y',
    timeFull: 'HH:mm:ss',
  );

  static const _dutch = DateLocale(
    months: [
      'januari',
      'februari',
      'maart',
      'april',
      'mei',
      'juni',
      'juli',
      'augustus',
      'september',
      'oktober',
      'november',
      'december',
    ],
    monthsShort: [
      'jan',
      'feb',
      'mrt',
      'apr',
      'mei',
      'jun',
      'jul',
      'aug',
      'sep',
      'okt',
      'nov',
      'dec',
    ],
    weekdays: [
      'zondag',
      'maandag',
      'dinsdag',
      'woensdag',
      'donderdag',
      'vrijdag',
      'zaterdag',
    ],
    weekdaysShort: ['zo', 'ma', 'di', 'wo', 'do', 'vr', 'za'],
    dateStyles: ['EEEE d MMMM y', 'd MMMM y', 'd MMM y', 'dd-MM-y'],
    numeric: 'dd-MM-y',
    timeFull: 'HH:mm:ss',
    weekdayJoin: ' ',
    glueLong: " 'om' ",
  );

  static const _swedish = DateLocale(
    months: [
      'januari',
      'februari',
      'mars',
      'april',
      'maj',
      'juni',
      'juli',
      'augusti',
      'september',
      'oktober',
      'november',
      'december',
    ],
    monthsShort: [
      'jan.',
      'feb.',
      'mars',
      'apr.',
      'maj',
      'juni',
      'juli',
      'aug.',
      'sep.',
      'okt.',
      'nov.',
      'dec.',
    ],
    weekdays: [
      'söndag',
      'måndag',
      'tisdag',
      'onsdag',
      'torsdag',
      'fredag',
      'lördag',
    ],
    weekdaysShort: ['sön', 'mån', 'tis', 'ons', 'tors', 'fre', 'lör'],
    dateStyles: ['EEEE d MMMM y', 'd MMMM y', 'd MMM y', 'y-MM-dd'],
    numeric: 'y-MM-dd',
    timeFull: 'HH:mm:ss',
    gluePlain: ' ',
    glueLong: " 'kl'. ",
    weekdayJoin: ' ',
  );

  static const _chinese = DateLocale(
    months: [
      '一月',
      '二月',
      '三月',
      '四月',
      '五月',
      '六月',
      '七月',
      '八月',
      '九月',
      '十月',
      '十一月',
      '十二月',
    ],
    monthsShort: [
      '1月',
      '2月',
      '3月',
      '4月',
      '5月',
      '6月',
      '7月',
      '8月',
      '9月',
      '10月',
      '11月',
      '12月',
    ],
    weekdays: [
      '星期日',
      '星期一',
      '星期二',
      '星期三',
      '星期四',
      '星期五',
      '星期六',
    ],
    weekdaysShort: ['周日', '周一', '周二', '周三', '周四', '周五', '周六'],
    standaloneMonths: [
      '一月',
      '二月',
      '三月',
      '四月',
      '五月',
      '六月',
      '七月',
      '八月',
      '九月',
      '十月',
      '十一月',
      '十二月',
    ],
    dateStyles: ['y年M月d日EEEE', 'y年M月d日', 'y年M月d日', 'y/M/d'],
    numeric: 'y/M/d',
    timeFull: 'HH:mm:ss',
    timePadded: true,
    gluePlain: ' ',
    glueLong: ' ',
    weekdayJoin: '',
    weekdayAfter: true,
    abbreviated: 'y年M月d日',
    cjk: true,
  );

  static const _korean = DateLocale(
    months: [
      '1월',
      '2월',
      '3월',
      '4월',
      '5월',
      '6월',
      '7월',
      '8월',
      '9월',
      '10월',
      '11월',
      '12월',
    ],
    monthsShort: [
      '1월',
      '2월',
      '3월',
      '4월',
      '5월',
      '6월',
      '7월',
      '8월',
      '9월',
      '10월',
      '11월',
      '12월',
    ],
    weekdays: [
      '일요일',
      '월요일',
      '화요일',
      '수요일',
      '목요일',
      '금요일',
      '토요일',
    ],
    weekdaysShort: ['일', '월', '화', '수', '목', '금', '토'],
    dateStyles: ['y년 M월 d일 EEEE', 'y년 M월 d일', 'y. M. d.', 'yy. M. d.'],
    numeric: 'y. M. d.',
    timeFull: 'a h:mm:ss',
    hour12: true,
    gluePlain: ' ',
    glueLong: ' ',
    weekdayJoin: ' ',
    weekdayAfter: true,
    am: '오전',
    pm: '오후',
    ampmBefore: true,
    abbreviated: 'y년 M월 d일',
    cjk: true,
  );

  static final _cache = <String, DateLocale>{};

  static DateLocale of(String tag) {
    final lower = tag.toLowerCase();
    return _cache[lower] ??= _build(lower);
  }

  static DateLocale _build(String lower) {
    final parts = lower.split('-');
    final language = parts.first;
    final region = switch (parts.length > 1) {
      true => parts.last,
      false => '',
    };
    return switch (language) {
      'en' => switch (region) {
        'gb' || 'ie' || 'nz' || 'za' || 'in' => _britain,
        'ca' => _canada,
        'au' => _australia,
        _ => english,
      },
      'de' => _german,
      'fr' => _french,
      'es' => _spanish,
      'ja' => _japanese,
      'it' => _italian,
      'pt' => _portuguese,
      'ru' || 'uk' || 'be' => _russian,
      'nl' => _dutch,
      'sv' => _swedish,
      'zh' => _chinese,
      'ko' => _korean,
      _ => english,
    };
  }
}
