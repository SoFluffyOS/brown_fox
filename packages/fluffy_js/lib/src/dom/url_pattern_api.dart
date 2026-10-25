import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/url_api.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/dom/url_pattern_parser.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

const List<String> _componentNames = [
  'protocol',
  'username',
  'password',
  'hostname',
  'port',
  'pathname',
  'search',
  'hash',
];

/// One component of a pattern, compiled to a regular expression.
final class _Compiled {
  _Compiled(this.pattern, this.regExp, this.names, this.hasRegexGroups);

  final String pattern;
  final RegExp regExp;
  final List<String> names;
  final bool hasRegexGroups;
}

/// A `URLPattern`.
final class JsUrlPattern extends JsObject {
  JsUrlPattern(super.proto, this.components);

  final Map<String, _Compiled> components;

  @override
  String get className => 'URLPattern';

  bool get hasRegExpGroups =>
      components.values.any((component) => component.hasRegexGroups);
}

/// `URLPattern`: match URLs against patterns such as
/// `https://example.com/books/:id`.
final class UrlPatternApi {
  UrlPatternApi(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;

  late final JsObject proto;

  JsUrlPattern _self(Object? value) {
    if (value is JsUrlPattern) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void install() {
    proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    proto.put('@@toStringTag', 'URLPattern');
    vm.defineConstructor(
      'URLPattern',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'URLPattern': Please use the 'new' operator.",
      ),
      (args, target) {
        final shape = vm.prototypeFor(target, proto);
        try {
          return JsUrlPattern(shape, _compileInput(args));
        } on PatternException catch (error) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'URLPattern': ${error.message}",
          );
        }
      },
    );
    vm.fillOnFirstUse([proto], () {
      for (final name in _componentNames) {
        vm.accessor(proto, name, (thisValue, _) {
          final component = _self(thisValue).components[name];
          return component?.pattern ?? '*';
        });
      }
      vm.accessor(
        proto,
        'hasRegExpGroups',
        (thisValue, _) => _self(thisValue).hasRegExpGroups,
      );
      vm.method(proto, 'test', (thisValue, args) {
        return _match(_self(thisValue), args) != null;
      }, arity: 1);
      vm.method(proto, 'exec', (thisValue, args) {
        final pattern = _self(thisValue);
        final matched = _match(pattern, args);
        if (matched == null) return null;
        return _result(pattern, matched, args);
      }, arity: 1);
    });
  }

  // ───────────── compiling ─────────────

  String _segmentRegex(String component) => switch (component) {
    'pathname' => '[^/]+?',
    'hostname' => r'[^.]+?',
    _ => r'[\s\S]+?',
  };

  String _prefixCodePoint(String component) => switch (component) {
    'pathname' => '/',
    _ => '',
  };

  _Compiled _compile(String component, String pattern, bool ignoreCase) {
    final segment = _segmentRegex(component);
    final parts = parsePattern(
      pattern,
      prefixCodePoint: _prefixCodePoint(component),
      segmentRegex: segment,
      canonicalize: switch (component) {
        'protocol' || 'hostname' => (text) => text.toLowerCase(),
        _ => null,
      },
    );
    final generated = generateRegex(parts, segment);
    return _Compiled(
      patternString(parts, segment, _prefixCodePoint(component)),
      RegExp(generated.source, caseSensitive: !ignoreCase, dotAll: true),
      generated.names,
      generated.hasRegexGroups,
    );
  }

  /// The component patterns an input describes: a dictionary, or a pattern
  /// string with an optional base URL, and the options.
  Map<String, _Compiled> _compileInput(List<Object?> args) {
    final input = switch (argAt(args, 0)) {
      final Object? value when isNullish(value) => vm.newObject(),
      final value => value,
    };
    var baseUrl = '';
    Object? options;
    final second = argAt(args, 1);
    if (second is String) {
      baseUrl = second;
      options = argAt(args, 2);
    } else {
      options = second;
    }
    final ignoreCase = switch (options) {
      final JsObject bag => vm.toBoolean(vm.getProp(bag, 'ignoreCase')),
      _ => false,
    };
    final init = <String, String>{};
    switch (input) {
      case final JsObject dictionary when input is! JsFunction:
        for (final name in [..._componentNames, 'baseURL']) {
          final value = vm.getProp(dictionary, name);
          if (!isNullish(value)) init[name] = vm.toStringValue(value);
        }
        if (baseUrl.isNotEmpty) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'URLPattern': Invalid construction: a base URL was given with a dictionary",
          );
        }
      default:
        final text = switch (input) {
          null => '',
          _ when isNullish(input) => '',
          _ => vm.toStringValue(input),
        };
        init.addAll(_splitPatternString(text));
        if (baseUrl.isNotEmpty) init['baseURL'] = baseUrl;
        if (init.remove('_relative') != null && baseUrl.isEmpty) {
          throw const PatternException(
            'Relative constructor string must have a base URL',
          );
        }
    }
    final resolved = _applyBase(init);
    return {
      for (final name in _componentNames)
        name: _compile(name, resolved[name] ?? '*', ignoreCase),
    };
  }

  /// Components before the first one a pattern names come from its base URL;
  /// the ones after it default to a wildcard.
  Map<String, String> _applyBase(Map<String, String> init) {
    final out = <String, String>{};
    final base = switch (init['baseURL']) {
      final String text => Uri.tryParse(text),
      null => null,
    };
    if (init.containsKey('baseURL') && (base == null || !base.hasScheme)) {
      throw const PatternException('Invalid base URL');
    }
    var inheriting = base != null;
    const inherited = {'protocol', 'hostname', 'port'};
    for (final name in _componentNames) {
      final given = init[name];
      if (given != null) {
        inheriting = false;
        out[name] = switch (name) {
          'search' => given.startsWith('?') ? given.substring(1) : given,
          'hash' => given.startsWith('#') ? given.substring(1) : given,
          'protocol' =>
            given.endsWith(':') ? given.substring(0, given.length - 1) : given,
          _ => given,
        };
        if (name == 'pathname' && base != null && !given.startsWith('/')) {
          final directory = UrlParts.pathname(
            base,
          ).replaceFirst(RegExp(r'[^/]*$'), '');
          out[name] = '$directory$given';
        }
        continue;
      }
      if (inheriting && base != null && inherited.contains(name)) {
        out[name] = _baseComponent(base, name);
        continue;
      }
      out[name] = '*';
    }
    return out;
  }

  String _baseComponent(Uri base, String name) => switch (name) {
    'protocol' => base.scheme,
    'username' => UrlParts.username(base),
    'password' => UrlParts.password(base),
    'hostname' => base.host,
    'port' => UrlParts.port(base),
    'pathname' => UrlParts.pathname(base),
    'search' => base.query,
    _ => base.fragment,
  };

  /// Splits `https://user:pw@host:8080/path?query#hash` the way the pattern
  /// constructor string parser does, keeping pattern syntax intact.
  Map<String, String> _splitPatternString(String text) {
    final out = <String, String>{};
    var rest = text;
    // Group depth keeps `?` and `#` inside `(...)` or `{...}` from splitting.
    int firstOutside(String source, String target) {
      var depth = 0;
      for (var i = 0; i < source.length; i++) {
        final char = source[i];
        if (char == r'\') {
          i++;
          continue;
        }
        if (char == '(' || char == '{') depth++;
        if (char == ')' || char == '}') depth--;
        if (depth == 0 && char == target) return i;
      }
      return -1;
    }

    final hashAt = firstOutside(rest, '#');
    if (hashAt >= 0) {
      out['hash'] = rest.substring(hashAt + 1);
      rest = rest.substring(0, hashAt);
    }
    final queryAt = _searchStart(rest);
    if (queryAt >= 0) {
      out['search'] = rest.substring(queryAt + 1);
      rest = rest.substring(0, queryAt);
    }
    final protocolMatch = RegExp(
      r'^([A-Za-z*][A-Za-z0-9+.\-*]*|\{[^}]*\}[?]?|[^:/]*?\([^)]*\)):',
    ).firstMatch(rest);
    if (protocolMatch != null) {
      out['protocol'] = protocolMatch.group(1) ?? '';
      rest = rest.substring(protocolMatch.end);
      if (rest.startsWith('//')) {
        rest = rest.substring(2);
        final slash = firstOutside(rest, '/');
        final authority = switch (slash) {
          < 0 => rest,
          _ => rest.substring(0, slash),
        };
        rest = switch (slash) {
          < 0 => '',
          _ => rest.substring(slash),
        };
        var hostPart = authority;
        final at = authority.lastIndexOf('@');
        if (at >= 0) {
          final credentials = authority.substring(0, at);
          hostPart = authority.substring(at + 1);
          final colon = firstOutside(credentials, ':');
          switch (colon) {
            case < 0:
              out['username'] = credentials;
            default:
              out['username'] = credentials.substring(0, colon);
              out['password'] = credentials.substring(colon + 1);
          }
        }
        final portColon = _lastColonOutside(hostPart);
        switch (portColon) {
          case < 0:
            out['hostname'] = hostPart;
          default:
            out['hostname'] = hostPart.substring(0, portColon);
            out['port'] = hostPart.substring(portColon + 1);
        }
        if (rest.isEmpty) rest = '/';
      }
      if (out.containsKey('hostname') && !out.containsKey('port')) {
        out['port'] = '';
      }
      out['pathname'] = rest;
      return _fillAfterProtocol(out);
    }
    out['pathname'] = rest;
    out['_relative'] = 'true';
    return out;
  }

  /// Where the search part starts: the first `?` that does not follow a
  /// group, since there it is the optional modifier.
  int _searchStart(String text) {
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == r'\') {
        i++;
        continue;
      }
      if (char == '(' || char == '{') depth++;
      if (char == ')' || char == '}') depth--;
      if (depth != 0 || char != '?') continue;
      final before = text.substring(0, i);
      final afterGroup =
          before.endsWith(')') ||
          before.endsWith('}') ||
          before.endsWith('*') ||
          RegExp(
            r'[:][\p{L}_$][\p{L}\p{N}_$]*$',
            unicode: true,
          ).hasMatch(before);
      if (!afterGroup) return i;
    }
    return -1;
  }

  /// A pattern with a protocol and no authority names no host; one with an
  /// authority and no search or hash leaves them as wildcards.
  Map<String, String> _fillAfterProtocol(Map<String, String> out) => out;

  int _lastColonOutside(String text) {
    var depth = 0;
    var found = -1;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == r'\') {
        i++;
        continue;
      }
      if (char == '(' || char == '{') depth++;
      if (char == ')' || char == '}') depth--;
      if (depth == 0 && char == ':') found = i;
    }
    // A colon that starts a `:name` group is not a port separator.
    if (found >= 0 &&
        found + 1 < text.length &&
        RegExp(r'[A-Za-z_$]').hasMatch(text[found + 1])) {
      return -1;
    }
    return found;
  }

  // ───────────── matching ─────────────

  /// The components of the URL an input names, or `null` when it is not one.
  Map<String, String>? _inputComponents(List<Object?> args) {
    final input = argAt(args, 0);
    final base = argAt(args, 1);
    switch (input) {
      case final JsUrl url:
        return _componentsOf(url.uri);
      case final JsObject dictionary when input is! JsFunction:
        final init = <String, String>{};
        for (final name in [..._componentNames, 'baseURL']) {
          final value = vm.getProp(dictionary, name);
          if (!isNullish(value)) init[name] = vm.toStringValue(value);
        }
        final baseText = init['baseURL'];
        final baseUri = switch (baseText) {
          final String text => Uri.tryParse(text),
          null => null,
        };
        final out = <String, String>{};
        var inheriting = baseUri != null;
        for (final name in _componentNames) {
          final given = init[name];
          if (given != null) {
            inheriting = false;
            out[name] = switch (name) {
              'search' => given.replaceFirst(RegExp(r'^\?'), ''),
              'hash' => given.replaceFirst(RegExp(r'^#'), ''),
              'protocol' => given.replaceFirst(RegExp(r':$'), ''),
              _ => given,
            };
            continue;
          }
          out[name] = switch ((inheriting, baseUri)) {
            (true, final Uri uri) => _baseComponent(uri, name),
            _ => '',
          };
        }
        return out;
      default:
        final text = vm.toStringValue(input);
        var uri = Uri.tryParse(text);
        if (!isNullish(base)) {
          final baseUri = switch (base) {
            final JsUrl url => url.uri,
            _ => Uri.tryParse(vm.toStringValue(base)),
          };
          if (baseUri == null || uri == null) return null;
          uri = baseUri.resolveUri(uri);
        }
        if (uri == null || !uri.hasScheme) return null;
        return _componentsOf(uri);
    }
  }

  Map<String, String> _componentsOf(Uri uri) {
    final port = switch ((uri.scheme, uri.hasPort, uri.port)) {
      ('http', _, 80) ||
      ('https', _, 443) ||
      ('ws', _, 80) ||
      ('wss', _, 443) => '',
      (_, true, final number) => '$number',
      _ => '',
    };
    return {
      'protocol': uri.scheme,
      'username': UrlParts.username(uri),
      'password': UrlParts.password(uri),
      'hostname': uri.host.toLowerCase(),
      'port': port,
      'pathname': UrlParts.pathname(uri),
      'search': uri.query,
      'hash': uri.fragment,
    };
  }

  /// Per component, the regexp match, or `null` when anything fails.
  Map<String, RegExpMatch>? _match(JsUrlPattern pattern, List<Object?> args) {
    final input = _inputComponents(args);
    if (input == null) return null;
    final matches = <String, RegExpMatch>{};
    for (final name in _componentNames) {
      final component = pattern.components[name];
      if (component == null) return null;
      final match = component.regExp.firstMatch(input[name] ?? '');
      if (match == null) return null;
      matches[name] = match;
    }
    return matches;
  }

  JsObject _result(
    JsUrlPattern pattern,
    Map<String, RegExpMatch> matches,
    List<Object?> args,
  ) {
    final result = vm.newObject();
    final inputs = <Object?>[argAt(args, 0)];
    if (args.length > 1 && !isNullish(args[1])) inputs.add(args[1]);
    final text = _inputComponents(args) ?? const {};
    // The members of a dictionary are read in alphabetical order.
    final ordered = [..._componentNames, 'inputs']..sort();
    for (final name in ordered) {
      if (name == 'inputs') {
        result.put('inputs', vm.newArray(inputs));
        continue;
      }
      final component = pattern.components[name];
      final match = matches[name];
      if (component == null || match == null) continue;
      final groups = vm.newObject();
      for (var i = 0; i < component.names.length; i++) {
        final value = match.group(i + 1);
        groups.put(component.names[i], switch (value) {
          final String found => found,
          null => undefined,
        });
      }
      final entry = vm.newObject()
        ..put('groups', groups)
        ..put('input', text[name] ?? '');
      result.put(name, entry);
    }
    return result;
  }
}
