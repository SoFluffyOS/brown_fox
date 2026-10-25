import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/punycode.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `URL`. Its `searchParams` stays linked: changing one rewrites the other.
final class JsUrl extends JsObject {
  JsUrl(super.proto, this.uri);

  Uri uri;
  JsSearchParams? params;

  @override
  String get className => 'URL';
}

/// A `URLSearchParams`, optionally owned by a [JsUrl].
final class JsSearchParams extends JsObject {
  JsSearchParams(super.proto, this.pairs, {this.owner});

  final List<(String, String)> pairs;
  final JsUrl? owner;

  @override
  String get className => 'URLSearchParams';

  /// The `application/x-www-form-urlencoded` form of the pairs.
  String serialize() => pairs
      .map((pair) => '${encodeForm(pair.$1)}=${encodeForm(pair.$2)}')
      .join('&');

  /// Pairs read from a query string, undoing `+` and percent escapes the
  /// way browsers do: a malformed escape stays as typed.
  static List<(String, String)> parse(String query) {
    final pairs = <(String, String)>[];
    for (final part in query.split('&')) {
      if (part.isEmpty) continue;
      final equals = part.indexOf('=');
      final key = equals < 0 ? part : part.substring(0, equals);
      final value = equals < 0 ? '' : part.substring(equals + 1);
      pairs.add((decodeForm(key), decodeForm(value)));
    }
    return pairs;
  }

  static String encodeForm(String text) {
    final out = StringBuffer();
    for (final byte in utf8.encode(text)) {
      final plain =
          (byte >= 0x30 && byte <= 0x39) ||
          (byte >= 0x41 && byte <= 0x5A) ||
          (byte >= 0x61 && byte <= 0x7A) ||
          byte == 0x2A ||
          byte == 0x2D ||
          byte == 0x2E ||
          byte == 0x5F;
      if (plain) {
        out.writeCharCode(byte);
        continue;
      }
      if (byte == 0x20) {
        out.write('+');
        continue;
      }
      out
        ..write('%')
        ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
    return out.toString();
  }

  static String decodeForm(String text) {
    final bytes = <int>[];
    final units = utf8.encode(text);
    for (var index = 0; index < units.length; index++) {
      final unit = units[index];
      if (unit == 0x2B) {
        bytes.add(0x20);
        continue;
      }
      final isEscape = unit == 0x25 && index + 2 < units.length;
      if (isEscape) {
        final high = _hex(units[index + 1]);
        final low = _hex(units[index + 2]);
        if (high >= 0 && low >= 0) {
          bytes.add(high * 16 + low);
          index += 2;
          continue;
        }
      }
      bytes.add(unit);
    }
    return utf8.decode(Uint8List.fromList(bytes), allowMalformed: true);
  }

  static int _hex(int unit) {
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
    if (unit >= 0x41 && unit <= 0x46) return unit - 0x41 + 10;
    if (unit >= 0x61 && unit <= 0x66) return unit - 0x61 + 10;
    return -1;
  }
}

/// `URL` and `URLSearchParams`.
final class UrlApi {
  UrlApi(this.ctx);

  final DomContext ctx;

  late final JsObject urlProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsObject paramsProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;

  Interpreter get vm => ctx.vm;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  JsUrl _self(Object? value) {
    if (value is JsUrl) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsSearchParams _params(Object? value) {
    if (value is JsSearchParams) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  /// [uri] with a Unicode host converted to its ASCII form.
  Uri _asciiHost(Uri uri) {
    if (!uri.hasAuthority || uri.host.isEmpty) return uri;
    final decoded = Uri.decodeComponent(uri.host);
    if (!decoded.codeUnits.any((unit) => unit > 0x7F)) return uri;
    return uri.replace(host: Punycode.hostToAscii(decoded));
  }

  Uri? _parse(Object? text, Object? base) {
    final raw = vm.toStringValue(text);
    final hasBase = !isNullish(base);
    Uri? parsed;
    if (hasBase) {
      final baseUri = switch (base) {
        final JsUrl url => url.uri,
        _ => Uri.tryParse(vm.toStringValue(base)),
      };
      if (baseUri == null || !baseUri.hasScheme) return null;
      final target = Uri.tryParse(raw.trim());
      if (target == null) return null;
      parsed = baseUri.resolveUri(target);
    } else {
      parsed = Uri.tryParse(raw.trim());
    }
    if (parsed == null || !parsed.hasScheme) return null;
    return _asciiHost(parsed);
  }

  JsUrl _build(List<Object?> args, JsObject target) {
    final uri = _parse(_arg(args, 0), _arg(args, 1));
    if (uri == null) {
      vm.throwError('TypeError', "Failed to construct 'URL': Invalid URL");
    }
    return JsUrl(vm.prototypeFor(target, urlProto), uri);
  }

  JsSearchParams _paramsOf(JsUrl url) {
    final known = url.params;
    if (known != null) return known;
    final created = JsSearchParams(
      paramsProto,
      JsSearchParams.parse(url.uri.query),
      owner: url,
    );
    url.params = created;
    return created;
  }

  /// Writes the pairs of [params] back to the query of the URL that owns it.
  void _write(JsSearchParams params) {
    final owner = params.owner;
    if (owner == null) return;
    final updated = UrlParts.withPart(owner.uri, 'search', params.serialize());
    if (updated != null) owner.uri = updated;
  }

  void _reload(JsUrl url) {
    final params = url.params;
    if (params == null) return;
    params.pairs
      ..clear()
      ..addAll(JsSearchParams.parse(url.uri.query));
  }

  void install() {
    _installUrl();
    _installParams();
  }

  void _installUrl() {
    final constructor = vm.defineConstructor(
      'URL',
      urlProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'URL': Please use the 'new' operator.",
      ),
      _build,
      arity: 1,
    );
    vm.fillOnFirstUse([urlProto, constructor], () {
      void field(String name, String Function(Uri) read) {
        vm.accessor(
          urlProto,
          name,
          (thisValue, _) => read(_self(thisValue).uri),
          (thisValue, args) {
            final url = _self(thisValue);
            final value = vm.toStringValue(_arg(args, 0));
            switch (name) {
              case 'href':
                final parsed = _parse(value, undefined);
                if (parsed == null) {
                  vm.throwError('TypeError', 'Invalid URL');
                }
                url.uri = parsed;
                _reload(url);
              case 'origin':
                break;
              default:
                final updated = UrlParts.withPart(url.uri, name, value);
                if (updated != null) url.uri = updated;
                if (name == 'search') _reload(url);
            }
            return undefined;
          },
        );
      }

      field('href', UrlParts.href);
      field('origin', UrlParts.origin);
      field('protocol', UrlParts.protocol);
      field('host', UrlParts.host);
      field('hostname', (uri) => uri.host);
      field('port', UrlParts.port);
      field('pathname', UrlParts.pathname);
      field('search', UrlParts.search);
      field('hash', UrlParts.hash);
      field('username', UrlParts.username);
      field('password', UrlParts.password);
      vm.accessor(
        urlProto,
        'searchParams',
        (thisValue, _) => _paramsOf(_self(thisValue)),
      );
      vm.method(
        urlProto,
        'toString',
        (thisValue, _) => UrlParts.href(_self(thisValue).uri),
      );
      vm.method(
        urlProto,
        'toJSON',
        (thisValue, _) => UrlParts.href(_self(thisValue).uri),
      );
      vm.method(constructor, 'canParse', (_, args) {
        return _parse(_arg(args, 0), _arg(args, 1)) != null;
      }, arity: 1);
      vm.method(constructor, 'parse', (_, args) {
        final uri = _parse(_arg(args, 0), _arg(args, 1));
        if (uri == null) return null;
        return JsUrl(urlProto, uri);
      }, arity: 1);
    });
  }

  /// Pairs from the first argument of `new URLSearchParams(init)`.
  List<(String, String)> _init(Object? init) {
    switch (init) {
      case final String text:
        return JsSearchParams.parse(switch (text.startsWith('?')) {
          true => text.substring(1),
          false => text,
        });
      case final JsSearchParams other:
        return List.of(other.pairs);
      case final JsObject object:
        final iterable = vm.getProp(object, '@@iterator');
        if (object is JsArray || iterable is JsFunction) {
          return [
            for (final pair in vm.iterableToList(object))
              switch (vm.iterableToList(pair)) {
                [final key, final value] => (
                  vm.toStringValue(key),
                  vm.toStringValue(value),
                ),
                _ => vm.throwError(
                  'TypeError',
                  "Failed to construct 'URLSearchParams': Each query pair must be an iterable [name, value] tuple",
                ),
              },
          ];
        }
        return [
          for (final key in object.ownKeys())
            (key, vm.toStringValue(vm.getProp(object, key))),
        ];
    }
    return const [];
  }

  void _installParams() {
    vm.defineConstructor(
      'URLSearchParams',
      paramsProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) => JsSearchParams(
        vm.prototypeFor(target, paramsProto),
        isNullish(_arg(args, 0)) ? [] : _init(_arg(args, 0)),
      ),
    );
    vm.fillOnFirstUse([paramsProto], () {
      final proto = paramsProto;
      vm.accessor(
        proto,
        'size',
        (thisValue, _) => _params(thisValue).pairs.length,
      );
      vm.method(proto, 'get', (thisValue, args) {
        final key = vm.toStringValue(_arg(args, 0));
        for (final pair in _params(thisValue).pairs) {
          if (pair.$1 == key) return pair.$2;
        }
        return null;
      }, arity: 1);
      vm.method(proto, 'getAll', (thisValue, args) {
        final key = vm.toStringValue(_arg(args, 0));
        return vm.newArray([
          for (final pair in _params(thisValue).pairs)
            if (pair.$1 == key) pair.$2,
        ]);
      }, arity: 1);
      vm.method(proto, 'has', (thisValue, args) {
        final key = vm.toStringValue(_arg(args, 0));
        final value = _arg(args, 1);
        final expected = switch (isNullish(value)) {
          true => null,
          false => vm.toStringValue(value),
        };
        return _params(thisValue).pairs.any(
          (pair) => pair.$1 == key && (expected == null || pair.$2 == expected),
        );
      }, arity: 1);
      vm.method(proto, 'set', (thisValue, args) {
        final params = _params(thisValue);
        final key = vm.toStringValue(_arg(args, 0));
        final entry = (key, vm.toStringValue(_arg(args, 1)));
        final index = params.pairs.indexWhere((pair) => pair.$1 == key);
        switch (index < 0) {
          case true:
            params.pairs.add(entry);
          case false:
            params.pairs[index] = entry;
            var seen = 0;
            params.pairs.removeWhere((pair) => pair.$1 == key && seen++ > 0);
        }
        _write(params);
        return undefined;
      }, arity: 2);
      vm.method(proto, 'append', (thisValue, args) {
        final params = _params(thisValue);
        params.pairs.add((
          vm.toStringValue(_arg(args, 0)),
          vm.toStringValue(_arg(args, 1)),
        ));
        _write(params);
        return undefined;
      }, arity: 2);
      vm.method(proto, 'delete', (thisValue, args) {
        final params = _params(thisValue);
        final key = vm.toStringValue(_arg(args, 0));
        final value = _arg(args, 1);
        final expected = switch (isNullish(value)) {
          true => null,
          false => vm.toStringValue(value),
        };
        params.pairs.removeWhere(
          (pair) => pair.$1 == key && (expected == null || pair.$2 == expected),
        );
        _write(params);
        return undefined;
      }, arity: 1);
      vm.method(proto, 'sort', (thisValue, _) {
        final params = _params(thisValue);
        final indexed = params.pairs.indexed.toList()
          ..sort((a, b) {
            final byKey = _compareUnits(a.$2.$1, b.$2.$1);
            if (byKey != 0) return byKey;
            return a.$1.compareTo(b.$1);
          });
        final sorted = [for (final item in indexed) item.$2];
        params.pairs
          ..clear()
          ..addAll(sorted);
        _write(params);
        return undefined;
      });
      vm.method(
        proto,
        'toString',
        (thisValue, _) => _params(thisValue).serialize(),
      );
      vm.method(proto, 'forEach', (thisValue, args) {
        final callback = _arg(args, 0);
        if (callback is! JsFunction) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'forEach' on 'URLSearchParams': parameter 1 is not of type 'Function'.",
          );
        }
        for (final pair in List.of(_params(thisValue).pairs)) {
          vm.call3(callback, _arg(args, 1), pair.$2, pair.$1, thisValue);
        }
        return undefined;
      }, arity: 1);
      JsObject entries(Object? thisValue) => vm.listIterator([
        for (final pair in _params(thisValue).pairs)
          vm.newArray([pair.$1, pair.$2]),
      ]);
      vm.method(proto, 'entries', (thisValue, _) => entries(thisValue));
      vm.method(proto, '@@iterator', (thisValue, _) => entries(thisValue));
      vm.method(
        proto,
        'keys',
        (thisValue, _) => vm.listIterator([
          for (final pair in _params(thisValue).pairs) pair.$1,
        ]),
      );
      vm.method(
        proto,
        'values',
        (thisValue, _) => vm.listIterator([
          for (final pair in _params(thisValue).pairs) pair.$2,
        ]),
      );
    });
  }

  int _compareUnits(String a, String b) {
    final length = switch (a.length < b.length) {
      true => a.length,
      false => b.length,
    };
    for (var index = 0; index < length; index++) {
      final difference = a.codeUnitAt(index) - b.codeUnitAt(index);
      if (difference != 0) return difference;
    }
    return a.length - b.length;
  }
}
