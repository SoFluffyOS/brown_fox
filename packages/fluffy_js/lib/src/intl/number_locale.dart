/// How a locale writes numbers: separators, grouping and where the currency
/// and percent signs go. Covers the languages pages most often ask for;
/// anything else is written the English way.
final class NumberLocale {
  const NumberLocale({
    this.decimal = '.',
    this.group = ',',
    this.minGrouping = 1,
    this.indian = false,
    this.minus = '-',
    this.currencyAfter = false,
    this.currencyGap = '',
    this.percentGap = '',
    this.percentBefore = false,
    this.compactShort,
  });

  final String decimal;
  final String group;

  /// Digits that must precede the first group separator: Spanish writes
  /// `1234` but `12.345`, so it needs two.
  final int minGrouping;
  final bool indian;
  final String minus;
  final bool currencyAfter;
  final String currencyGap;
  final String percentGap;
  final bool percentBefore;

  /// Short compact suffixes by thousands tier, where an empty entry means
  /// the tier is written in full. `null` uses English `K M B T`.
  final List<String>? compactShort;

  static const _nbsp = ' ';
  static const _narrow = ' ';

  static const _english = NumberLocale();
  static const _indian = NumberLocale(indian: true);
  static const _german = NumberLocale(
    decimal: ',',
    group: '.',
    currencyAfter: true,
    currencyGap: _nbsp,
    percentGap: _nbsp,
    compactShort: ['', '', 'Mio.', 'Mrd.', 'Bio.'],
  );
  static const _french = NumberLocale(
    decimal: ',',
    group: _narrow,
    currencyAfter: true,
    currencyGap: _nbsp,
    percentGap: _nbsp,
  );
  static const _spanish = NumberLocale(
    decimal: ',',
    group: '.',
    minGrouping: 2,
    currencyAfter: true,
    currencyGap: _nbsp,
    percentGap: _nbsp,
  );
  static const _italian = NumberLocale(
    decimal: ',',
    group: '.',
    minGrouping: 2,
    currencyAfter: true,
    currencyGap: _nbsp,
  );
  static const _portuguese = NumberLocale(
    decimal: ',',
    group: '.',
    currencyGap: _nbsp,
  );
  static const _russian = NumberLocale(
    decimal: ',',
    group: _nbsp,
    currencyAfter: true,
    currencyGap: _nbsp,
    percentGap: _nbsp,
  );
  static const _dutch = NumberLocale(
    decimal: ',',
    group: '.',
    currencyGap: _nbsp,
  );
  static const _swedish = NumberLocale(
    decimal: ',',
    group: _nbsp,
    minus: '−',
    currencyAfter: true,
    currencyGap: _nbsp,
    percentGap: _nbsp,
  );
  static const _polish = NumberLocale(
    decimal: ',',
    group: _nbsp,
    minGrouping: 2,
    currencyAfter: true,
    currencyGap: _nbsp,
  );
  static const _turkish = NumberLocale(
    decimal: ',',
    group: '.',
    percentBefore: true,
  );

  /// The number conventions for the BCP 47 [tag].
  static NumberLocale of(String tag) {
    final parts = tag.toLowerCase().split('-');
    final language = parts.first;
    final region = switch (parts.length > 1) {
      true => parts.last,
      false => '',
    };
    return switch (language) {
      'en' when region == 'in' => _indian,
      'hi' => _indian,
      'de' => switch (region) {
        'ch' || 'li' => const NumberLocale(group: '’'),
        _ => _german,
      },
      'fr' => switch (region) {
        'ch' => const NumberLocale(
          decimal: ',',
          group: _narrow,
          currencyAfter: true,
          currencyGap: _nbsp,
          percentGap: _narrow,
        ),
        _ => _french,
      },
      'es' => switch (region) {
        'mx' || 'us' => _english,
        _ => _spanish,
      },
      'it' => _italian,
      'pt' => switch (region) {
        'pt' => const NumberLocale(
          decimal: ',',
          group: _nbsp,
          minGrouping: 2,
          currencyAfter: true,
          currencyGap: _nbsp,
        ),
        _ => _portuguese,
      },
      'ru' || 'uk' || 'cs' || 'sk' || 'bg' => _russian,
      'nl' => _dutch,
      'sv' || 'nb' || 'no' || 'fi' || 'da' => switch (language) {
        'sv' => _swedish,
        _ => _russian,
      },
      'pl' => _polish,
      'tr' => _turkish,
      _ => _english,
    };
  }
}

/// Currency symbols as English writes them, with the few other locales
/// whose spelling of a common currency differs.
abstract final class Currencies {
  static const _symbols = {
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'JPY': '¥',
    'INR': '₹',
    'CNY': 'CN¥',
    'KRW': '₩',
    'CAD': r'CA$',
    'AUD': r'A$',
    'NZD': r'NZ$',
    'MXN': r'MX$',
    'BRL': r'R$',
    'HKD': r'HK$',
    'TWD': r'NT$',
    'ILS': '₪',
    'VND': '₫',
    'PHP': '₱',
    'XAF': 'FCFA',
    'XOF': 'F CFA',
    'XCD': r'EC$',
    'XPF': 'CFPF',
  };

  static const _narrowSymbols = {
    'CAD': r'$',
    'AUD': r'$',
    'NZD': r'$',
    'MXN': r'$',
    'HKD': r'$',
    'TWD': r'$',
    'CNY': '¥',
    'RUB': '₽',
    'PLN': 'zł',
    'SEK': 'kr',
    'NOK': 'kr',
    'DKK': 'kr',
    'TRY': '₺',
    'UAH': '₴',
    'CZK': 'Kč',
    'THB': '฿',
    'NGN': '₦',
    'BRL': r'R$',
  };

  static const _names = {
    'USD': ('US dollar', 'US dollars'),
    'EUR': ('euro', 'euros'),
    'GBP': ('British pound', 'British pounds'),
    'JPY': ('Japanese yen', 'Japanese yen'),
    'INR': ('Indian rupee', 'Indian rupees'),
    'CNY': ('Chinese yuan', 'Chinese yuan'),
    'KRW': ('South Korean won', 'South Korean won'),
    'CAD': ('Canadian dollar', 'Canadian dollars'),
    'AUD': ('Australian dollar', 'Australian dollars'),
    'CHF': ('Swiss franc', 'Swiss francs'),
    'MXN': ('Mexican peso', 'Mexican pesos'),
    'BRL': ('Brazilian real', 'Brazilian reals'),
    'RUB': ('Russian ruble', 'Russian rubles'),
    'SEK': ('Swedish krona', 'Swedish kronor'),
    'NZD': ('New Zealand dollar', 'New Zealand dollars'),
  };

  static const _zeroDecimals = {
    'JPY',
    'KRW',
    'VND',
    'CLP',
    'ISK',
    'UGX',
    'XAF',
    'XOF',
    'XPF',
    'PYG',
    'RWF',
  };
  static const _threeDecimals = {
    'BHD',
    'KWD',
    'JOD',
    'OMR',
    'TND',
    'IQD',
    'LYD',
  };

  static int digits(String code) {
    if (_zeroDecimals.contains(code)) return 0;
    if (_threeDecimals.contains(code)) return 3;
    return 2;
  }

  /// The sign for [code] in the locale [tag], or `null` to write the code.
  static String? symbol(String code, String tag, {bool narrow = false}) {
    final lower = tag.toLowerCase();
    if (narrow) {
      final short = _narrowSymbols[code];
      if (short != null) return short;
    }
    if (code == 'USD' && lower != 'en' && lower != 'en-us') {
      final language = lower.split('-').first;
      if (lower == 'en-gb' || lower == 'en-au' || lower == 'en-ca') {
        return switch (lower) {
          'en-gb' => 'US\$',
          'en-ca' => 'US\$',
          _ => r'USD',
        };
      }
      if (language != 'en') return r'$';
    }
    if (code == 'JPY' && lower.startsWith('ja')) return '￥';
    if (code == 'CNY' && lower.startsWith('zh')) return '¥';
    if (code == 'CAD' && lower == 'en-ca') return r'$';
    if (code == 'AUD' && lower == 'en-au') return r'$';
    if (code == 'BRL' && lower.startsWith('pt')) return r'R$';
    return _symbols[code];
  }

  static String name(String code, {required bool plural}) {
    final entry = _names[code];
    if (entry == null) return code;
    return switch (plural) {
      true => entry.$2,
      false => entry.$1,
    };
  }
}
