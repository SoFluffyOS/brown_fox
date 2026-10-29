import 'package:fluffy_css/src/grammar/css_token.dart';
import 'package:fluffy_css/src/values/math_fold.dart';
import 'package:fluffy_css/src/values/value_parser.dart';

/// The data types of a value definition that one token can be.
abstract final class ValueTypes {
  static const Set<String> _leaves = {
    'length',
    'length-percentage',
    'percentage',
    'number',
    'integer',
    'angle',
    'time',
    'resolution',
    'flex',
    'zero',
    'color',
    'string',
    'custom-ident',
    'dashed-ident',
    'ident',
    'url',
    'line-names',
    'counter-name',
    'container-ident',
    'scheme-ident',
    'will-change-ident',
    'nonzero-integer',
    'nonempty-string',
    'grid-ident',
    'ident-not-none',
    'legacy-image',
    'any',
  };

  /// Whether [name] is checked on one token here, as opposed to a macro the
  /// definitions spell out.
  static bool isLeaf(String name) => _leaves.contains(name);

  static const Set<String> _lengthUnits = {
    'px',
    'cm',
    'mm',
    'q',
    'in',
    'pt',
    'pc',
    'em',
    'rem',
    'ex',
    'rex',
    'ch',
    'rch',
    'cap',
    'rcap',
    'ic',
    'ric',
    'lh',
    'rlh',
    'vw',
    'vh',
    'vi',
    'vb',
    'vmin',
    'vmax',
    'svw',
    'svh',
    'svi',
    'svb',
    'svmin',
    'svmax',
    'lvw',
    'lvh',
    'lvi',
    'lvb',
    'lvmin',
    'lvmax',
    'dvw',
    'dvh',
    'dvi',
    'dvb',
    'dvmin',
    'dvmax',
    'cqw',
    'cqh',
    'cqi',
    'cqb',
    'cqmin',
    'cqmax',
  };

  static const Set<String> _angleUnits = {'deg', 'grad', 'rad', 'turn'};
  static const Set<String> _timeUnits = {'s', 'ms'};
  static const Set<String> _resolutionUnits = {'dpi', 'dpcm', 'dppx', 'x'};

  static const Set<String> _wide = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
    'default',
  };

  static const Set<String> _legacyImages = {
    '-webkit-linear-gradient',
    '-webkit-radial-gradient',
    '-webkit-repeating-linear-gradient',
    '-webkit-repeating-radial-gradient',
    '-webkit-gradient',
    '-webkit-image-set',
    '-moz-linear-gradient',
    '-moz-radial-gradient',
    '-o-linear-gradient',
    '-ms-linear-gradient',
    '-webkit-cross-fade',
  };

  /// Whether [token] is a value of the data type [name] that is no smaller
  /// than [min] when it is a plain number.
  static bool matches(String name, CssToken token, double min, double max) {
    switch (name) {
      case 'length':
        return _length(token, min, percentage: false);
      case 'length-percentage':
        return _length(token, min, percentage: true);
      case 'percentage':
        return switch (token.kind) {
          TokenKind.percent => token.value >= min,
          TokenKind.function => _math(token) == '%',
          _ => false,
        };
      case 'number':
        return switch (token.kind) {
          TokenKind.number => token.value >= min && token.value <= max,
          TokenKind.function => _math(token) == '',
          _ => false,
        };
      case 'integer':
        return switch (token.kind) {
          TokenKind.number =>
            token.isInteger && token.value >= min && token.value <= max,
          TokenKind.function => _math(token) == '',
          _ => false,
        };
      case 'zero':
        return token.kind == TokenKind.number && token.value == 0;
      case 'angle':
        return _dimension(token, _angleUnits, 'deg', -double.infinity);
      case 'time':
        return _dimension(token, _timeUnits, 's', min);
      case 'resolution':
        return _dimension(token, _resolutionUnits, 'dppx', min);
      case 'flex':
        final isFlex = token.kind == TokenKind.dimension && token.name == 'fr';
        return isFlex && token.value >= min;
      case 'color':
        return _color(token);
      case 'string':
        return token.kind == TokenKind.string;
      case 'ident':
        return token.kind == TokenKind.ident;
      case 'custom-ident':
        return token.kind == TokenKind.ident && !_wide.contains(token.name);
      case 'counter-name':
        final isName = token.kind == TokenKind.ident;
        return isName && !_wide.contains(token.name) && token.name != 'none';
      case 'container-ident':
        final isName =
            token.kind == TokenKind.ident && !_wide.contains(token.name);
        return isName &&
            !const {'none', 'and', 'not', 'or'}.contains(token.name);
      case 'scheme-ident':
        final isName =
            token.kind == TokenKind.ident && !_wide.contains(token.name);
        return isName && token.name != 'normal' && token.name != 'only';
      case 'will-change-ident':
        final isName =
            token.kind == TokenKind.ident && !_wide.contains(token.name);
        return isName &&
            !const {'none', 'all', 'auto', 'will-change'}.contains(token.name);
      case 'nonzero-integer':
        if (token.kind == TokenKind.function) return _math(token) == '';
        return token.kind == TokenKind.number &&
            token.isInteger &&
            token.value != 0;
      case 'nonempty-string':
        return token.kind == TokenKind.string && token.text.length > 2;
      case 'grid-ident':
        final isName =
            token.kind == TokenKind.ident && !_wide.contains(token.name);
        return isName && token.name != 'span' && token.name != 'auto';
      case 'ident-not-none':
        final isName =
            token.kind == TokenKind.ident && !_wide.contains(token.name);
        return isName && token.name != 'none';
      case 'dashed-ident':
        return token.kind == TokenKind.ident && token.name.startsWith('--');
      case 'url':
        return token.kind == TokenKind.function && token.name == 'url';
      case 'line-names':
        return _lineNames(token);
      case 'legacy-image':
        final isLegacy =
            token.kind == TokenKind.function &&
            _legacyImages.contains(token.name);
        return isLegacy && token.inner.trim().isNotEmpty;
      case 'any':
        return true;
    }
    return false;
  }

  static bool _length(
    CssToken token,
    double min, {
    required bool percentage,
  }) {
    switch (token.kind) {
      case TokenKind.dimension:
        return _lengthUnits.contains(token.name) && token.value >= min;
      case TokenKind.number:
        return token.value == 0;
      case TokenKind.percent:
        return percentage && token.value >= min;
      case TokenKind.function:
        final unit = _math(token);
        if (unit == 'px') return true;
        if (unit == '%') return percentage;
        if (unit != null) return _lengthUnits.contains(unit);
        return _relativeLength(token, percentage: percentage);
      default:
        return false;
    }
  }

  /// A math function of lengths that wait for a layout: `calc()` with an
  /// `em` or a percentage in it. The parser that reads lengths is the one
  /// that knows.
  static bool _relativeLength(CssToken token, {required bool percentage}) {
    final value = ValueParser.length(token.text);
    if (value == null) return false;
    if (percentage) return true;
    return value.percent == 0 && !token.text.contains('%');
  }

  /// The unit a math function in [token] works out to, `''` for a number,
  /// or `null` when it is no math function or has no type to give.
  static String? _math(CssToken token) {
    if (!MathFold.folds(token.name)) return null;
    final result = MathFold.evaluate(token.text);
    if (result == null) return null;
    return result.unit;
  }

  static bool _dimension(
    CssToken token,
    Set<String> units,
    String canonical,
    double min,
  ) {
    switch (token.kind) {
      case TokenKind.dimension:
        return units.contains(token.name) && token.value >= min;
      case TokenKind.function:
        return _math(token) == canonical;
      default:
        return false;
    }
  }

  static const Set<String> _engineColors = {
    '-webkit-focus-ring-color',
    '-webkit-link',
    '-webkit-activelink',
    '-webkit-text',
  };

  static bool _color(CssToken token) {
    final kinds = {TokenKind.ident, TokenKind.hash, TokenKind.function};
    if (!kinds.contains(token.kind)) return false;
    if (_engineColors.contains(token.name)) return true;
    return ValueParser.color(token.text) != null;
  }

  static bool _lineNames(CssToken token) {
    if (token.kind != TokenKind.bracket) return false;
    final names = CssTokenizer.tokenize(token.inner);
    if (names == null) return false;
    for (final name in names) {
      final isIdent = name.kind == TokenKind.ident;
      if (!isIdent || _wide.contains(name.name) || name.name == 'span') {
        return false;
      }
    }
    return true;
  }
}
