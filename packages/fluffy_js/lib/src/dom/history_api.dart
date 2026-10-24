import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

final class _Entry {
  _Entry(this.url, this.state);

  String url;
  Object? state;
}

/// `location` and `history`: the session entries of the one document, with
/// `popstate` and `hashchange` for moves that stay inside it. Anything that
/// would load another document goes to the host through `navigate`.
final class HistoryApi {
  HistoryApi(this.ctx, this.targets, this.exceptions, this.dispatchWindow);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final void Function(JsEvent event) dispatchWindow;

  late final List<_Entry> _entries = [_Entry(ctx.baseUrl, null)];
  var _index = 0;
  var _scrollRestoration = 'auto';

  Interpreter get vm => ctx.vm;
  JsObject get window => vm.globalObject;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  Uri _uri() => Uri.tryParse(ctx.baseUrl) ?? Uri.parse('about:blank');

  void install() {
    _installLocation();
    _installHistory();
  }

  JsObject _constructed(String name) {
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    return JsObject(proto);
  }

  Object? _clone(Object? value) {
    final clone = vm.globalObject.lookup('structuredClone');
    if (clone is! JsFunction) return value;
    return vm.callFunction(clone, undefined, [value]);
  }

  /// Whether [target] differs from the current address only by its fragment.
  bool _sameDocument(String target) {
    final current = _uri();
    final next = Uri.tryParse(target);
    if (next == null) return false;
    return current.removeFragment() == next.removeFragment() &&
        next.hasFragment;
  }

  void _fireLater(void Function() body) {
    switch (ctx.schedule) {
      case final schedule?:
        schedule(body, 0);
      case null:
        vm.microtasks.add(body);
    }
  }

  void _fire(String name, String eventClass, Map<String, Object?> properties) {
    final event = targets.make(
      name,
      eventClass: eventClass,
      properties: properties,
    );
    dispatchWindow(event);
  }

  /// Moves to [target] without loading: a new entry (or the current one
  /// when [replace] is set) and a `hashchange` when the fragment changed.
  void _enterFragment(String target, {required bool replace}) {
    final before = ctx.baseUrl;
    if (before == target) return;
    switch (replace) {
      case true:
        _entries[_index] = _Entry(target, null);
      case false:
        _entries
          ..removeRange(_index + 1, _entries.length)
          ..add(_Entry(target, null));
        _index = _entries.length - 1;
    }
    ctx.baseUrl = target;
    _fireLater(
      () => _fire('hashchange', 'HashChangeEvent', {
        'oldURL': before,
        'newURL': target,
      }),
    );
  }

  void _go(String raw, {required bool replace}) {
    final target = UrlParts.resolve(ctx.baseUrl, raw);
    if (_sameDocument(target)) {
      _enterFragment(target, replace: replace);
      return;
    }
    ctx.environment.navigate(target);
  }

  void _installLocation() {
    final location = _constructed('Location');
    window.put('location', location);
    ctx.document.put('location', location);
    void field(
      String name,
      String Function(Uri) read, {
      void Function(String)? write,
    }) {
      vm.accessor(
        location,
        name,
        (_, _) => read(_uri()),
        write == null
            ? null
            : (_, args) {
                write(vm.toStringValue(_arg(args, 0)));
                return undefined;
              },
      );
    }

    void part(String name) {
      field(
        name,
        switch (name) {
          'protocol' => UrlParts.protocol,
          'host' => UrlParts.host,
          'hostname' => (uri) => uri.host,
          'port' => UrlParts.port,
          'pathname' => UrlParts.pathname,
          _ => UrlParts.search,
        },
        write: (value) {
          final next = UrlParts.withPart(_uri(), name, value);
          if (next != null) ctx.environment.navigate(UrlParts.href(next));
        },
      );
    }

    field('href', UrlParts.href, write: (value) => _go(value, replace: false));
    field('origin', UrlParts.origin);
    for (final name in const [
      'protocol',
      'host',
      'hostname',
      'port',
      'pathname',
      'search',
    ]) {
      part(name);
    }
    field(
      'hash',
      UrlParts.hash,
      write: (fragment) {
        final text = switch (fragment.startsWith('#')) {
          true => fragment.substring(1),
          false => fragment,
        };
        final next = _uri().replace(fragment: text);
        _enterFragment(
          switch (text.isEmpty) {
            true => UrlParts.href(next).replaceFirst(RegExp(r'#$'), ''),
            false => UrlParts.href(next),
          },
          replace: false,
        );
      },
    );
    location.put('ancestorOrigins', vm.newArray());
    vm.method(location, 'assign', (_, args) {
      _go(vm.toStringValue(_arg(args, 0)), replace: false);
      return undefined;
    });
    vm.method(location, 'replace', (_, args) {
      _go(vm.toStringValue(_arg(args, 0)), replace: true);
      return undefined;
    });
    vm.method(location, 'reload', (_, _) {
      ctx.environment.navigate(ctx.baseUrl);
      return undefined;
    });
    vm.method(location, 'toString', (_, _) => ctx.baseUrl);
  }

  void _installHistory() {
    final history = _constructed('History');
    window.put('history', history);
    String resolveUrl(Object? url, String method) {
      if (isNullish(url)) return ctx.baseUrl;
      final target = UrlParts.resolve(ctx.baseUrl, vm.toStringValue(url));
      final current = _uri();
      final next = Uri.tryParse(target);
      final sameOrigin =
          next != null &&
          (UrlParts.origin(next) == UrlParts.origin(current) ||
              !next.hasAuthority);
      if (!sameOrigin) {
        throw JsThrow(
          exceptions.make(
            'SecurityError',
            "Failed to execute '$method' on 'History': A history state object with URL '$target' cannot be created in a document with origin '${UrlParts.origin(current)}' and URL '${ctx.baseUrl}'.",
          ),
        );
      }
      return target;
    }

    vm.method(history, 'pushState', (_, args) {
      final state = _clone(_arg(args, 0));
      final url = resolveUrl(_arg(args, 2), 'pushState');
      _entries
        ..removeRange(_index + 1, _entries.length)
        ..add(_Entry(url, state));
      _index = _entries.length - 1;
      ctx.baseUrl = url;
      return undefined;
    }, arity: 2);
    vm.method(history, 'replaceState', (_, args) {
      final state = _clone(_arg(args, 0));
      final url = resolveUrl(_arg(args, 2), 'replaceState');
      _entries[_index] = _Entry(url, state);
      ctx.baseUrl = url;
      return undefined;
    }, arity: 2);
    void travel(int delta) {
      final target = _index + delta;
      if (target < 0 || target >= _entries.length || delta == 0) return;
      _fireLater(() {
        final current = _index + delta;
        if (current < 0 || current >= _entries.length) return;
        final before = ctx.baseUrl;
        _index = current;
        final entry = _entries[_index];
        ctx.baseUrl = entry.url;
        _fire('popstate', 'PopStateEvent', {'state': entry.state});
        final fragmentOnly =
            before != entry.url &&
            Uri.tryParse(before)?.removeFragment() ==
                Uri.tryParse(entry.url)?.removeFragment();
        if (fragmentOnly) {
          _fire('hashchange', 'HashChangeEvent', {
            'oldURL': before,
            'newURL': entry.url,
          });
        }
      });
    }

    vm.method(history, 'back', (_, _) {
      travel(-1);
      return undefined;
    });
    vm.method(history, 'forward', (_, _) {
      travel(1);
      return undefined;
    });
    vm.method(history, 'go', (_, args) {
      travel(vm.toInteger(_arg(args, 0)));
      return undefined;
    });
    vm.accessor(history, 'length', (_, _) => _entries.length);
    vm.accessor(history, 'state', (_, _) => _entries[_index].state);
    vm.accessor(history, 'scrollRestoration', (_, _) => _scrollRestoration, (
      _,
      args,
    ) {
      final value = vm.toStringValue(_arg(args, 0));
      if (value == 'auto' || value == 'manual') _scrollRestoration = value;
      return undefined;
    });
  }
}
