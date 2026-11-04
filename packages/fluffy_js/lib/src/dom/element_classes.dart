import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/svg_geometry.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The `HTMLAnchorElement`, `SVGElement` and friends: one prototype per kind
/// of element, chosen from the tag when a node is first wrapped.
///
/// Prototypes are shared and made once, so an element costs nothing extra.
final class ElementClasses {
  ElementClasses(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  static const _html = <String, List<String>>{
    'HTMLAnchorElement': ['a'],
    'HTMLAreaElement': ['area'],
    'HTMLAudioElement': ['audio'],
    'HTMLBaseElement': ['base'],
    'HTMLBodyElement': ['body'],
    'HTMLBRElement': ['br'],
    'HTMLButtonElement': ['button'],
    'HTMLCanvasElement': ['canvas'],
    'HTMLDataElement': ['data'],
    'HTMLDetailsElement': ['details'],
    'HTMLDialogElement': ['dialog'],
    'HTMLDivElement': ['div'],
    'HTMLDListElement': ['dl'],
    'HTMLEmbedElement': ['embed'],
    'HTMLFieldSetElement': ['fieldset'],
    'HTMLFormElement': ['form'],
    'HTMLHeadElement': ['head'],
    'HTMLHeadingElement': ['h1', 'h2', 'h3', 'h4', 'h5', 'h6'],
    'HTMLHRElement': ['hr'],
    'HTMLHtmlElement': ['html'],
    'HTMLIFrameElement': ['iframe'],
    'HTMLImageElement': ['img'],
    'HTMLInputElement': ['input'],
    'HTMLLabelElement': ['label'],
    'HTMLLegendElement': ['legend'],
    'HTMLLIElement': ['li'],
    'HTMLLinkElement': ['link'],
    'HTMLMapElement': ['map'],
    'HTMLMetaElement': ['meta'],
    'HTMLMeterElement': ['meter'],
    'HTMLModElement': ['ins', 'del'],
    'HTMLOListElement': ['ol'],
    'HTMLObjectElement': ['object'],
    'HTMLOptGroupElement': ['optgroup'],
    'HTMLOptionElement': ['option'],
    'HTMLOutputElement': ['output'],
    'HTMLParagraphElement': ['p'],
    'HTMLPictureElement': ['picture'],
    'HTMLPreElement': ['pre'],
    'HTMLProgressElement': ['progress'],
    'HTMLQuoteElement': ['blockquote', 'q'],
    'HTMLScriptElement': ['script'],
    'HTMLSelectElement': ['select'],
    'HTMLSlotElement': ['slot'],
    'HTMLSourceElement': ['source'],
    'HTMLSpanElement': ['span'],
    'HTMLStyleElement': ['style'],
    'HTMLTableCaptionElement': ['caption'],
    'HTMLTableCellElement': ['td', 'th'],
    'HTMLTableColElement': ['col', 'colgroup'],
    'HTMLTableElement': ['table'],
    'HTMLTableSectionElement': ['thead', 'tbody', 'tfoot'],
    'HTMLTableRowElement': ['tr'],
    'HTMLTemplateElement': ['template'],
    'HTMLTextAreaElement': ['textarea'],
    'HTMLTimeElement': ['time'],
    'HTMLTitleElement': ['title'],
    'HTMLTrackElement': ['track'],
    'HTMLUListElement': ['ul'],
    'HTMLVideoElement': ['video'],
  };

  static const _svg = <String, List<String>>{
    'SVGSVGElement': ['svg'],
    'SVGGElement': ['g'],
    'SVGPathElement': ['path'],
    'SVGTextElement': ['text'],
    'SVGImageElement': ['image'],
    'SVGCircleElement': ['circle'],
    'SVGRectElement': ['rect'],
    'SVGEllipseElement': ['ellipse'],
    'SVGLineElement': ['line'],
    'SVGPolylineElement': ['polyline'],
    'SVGPolygonElement': ['polygon'],
    'SVGDefsElement': ['defs'],
    'SVGUseElement': ['use'],
    'SVGSymbolElement': ['symbol'],
    'SVGClipPathElement': ['clippath'],
    'SVGMaskElement': ['mask'],
    'SVGPatternElement': ['pattern'],
    'SVGLinearGradientElement': ['lineargradient'],
    'SVGRadialGradientElement': ['radialgradient'],
    'SVGStopElement': ['stop'],
    'SVGTSpanElement': ['tspan'],
    'SVGForeignObjectElement': ['foreignobject'],
    'SVGFilterElement': ['filter'],
    'SVGMarkerElement': ['marker'],
  };

  static const _graphics = {
    'SVGSVGElement',
    'SVGGElement',
    'SVGPathElement',
    'SVGTextElement',
    'SVGImageElement',
    'SVGCircleElement',
    'SVGRectElement',
    'SVGEllipseElement',
    'SVGLineElement',
    'SVGPolylineElement',
    'SVGPolygonElement',
    'SVGUseElement',
    'SVGTSpanElement',
    'SVGForeignObjectElement',
  };

  late final int _fragmentAtom = arena.atoms.intern('#fragment');

  void install() {
    final elementProto = ctx.elementProto;
    final htmlProto = ctx.htmlElementProto = JsObject(elementProto)
      ..hidesFromEnumeration = true;
    final svgProto = ctx.svgElementProto = JsObject(elementProto)
      ..hidesFromEnumeration = true;
    _constructor('Element', elementProto);
    _constructor('HTMLElement', htmlProto);
    _constructor('SVGElement', svgProto);
    final graphics = JsObject(svgProto)..hidesFromEnumeration = true;
    _constructor('SVGGraphicsElement', graphics);
    SvgGeometry(ctx).install(graphics);
    _constructor('HTMLUnknownElement', JsObject(htmlProto));
    for (final entry in _html.entries) {
      final proto = JsObject(htmlProto)..hidesFromEnumeration = true;
      _constructor(entry.key, proto);
      for (final tag in entry.value) {
        ctx.tagProtos[arena.atoms.intern(tag)] = proto;
      }
    }
    for (final entry in _svg.entries) {
      final parent = switch (_graphics.contains(entry.key)) {
        true => graphics,
        false => svgProto,
      };
      final proto = JsObject(parent)..hidesFromEnumeration = true;
      _constructor(entry.key, proto);
      for (final tag in entry.value) {
        ctx.tagProtos[arena.atoms.intern(tag)] = proto;
      }
    }
    _addressProperties(Atoms.a, 'href');
    _addressProperties(arena.atoms.intern('area'), 'href');
    for (final tag in const ['link', 'base']) {
      _resolved(arena.atoms.intern(tag), 'href');
    }
    for (final tag in const [
      'img',
      'script',
      'iframe',
      'source',
      'video',
      'audio',
      'embed',
      'track',
      'input',
    ]) {
      _resolved(arena.atoms.intern(tag), 'src');
    }
    _template();
    _script();
    ctx
      ..adoptTemplates = adoptTemplates
      ..templateContent = contentOf;
    adoptTemplates(0);
  }

  void _constructor(String name, JsObject proto) {
    Never illegal() => vm.throwError('TypeError', 'Illegal constructor');
    final function = vm.makeNative(
      name,
      (_, _) => illegal(),
      construct: (_, target) {
        // Only `HTMLElement` can be subclassed, by custom element classes.
        final make = ctx.constructHtmlElement;
        if (name != 'HTMLElement' || make == null) illegal();
        return make(target);
      },
    );
    function.put('prototype', proto);
    function.nonEnumerable = prototypeHiddenKeys;
    proto.put('constructor', function);
    proto.nonEnumerable = switch (proto.nonEnumerable) {
      null => constructorHiddenKeys,
      final hidden => {...hidden, 'constructor'},
    };
    vm.globalObject.put(name, function);
  }

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  /// `href` or `src` read as the absolute address, set as written.
  void _resolved(int tag, String property) {
    final proto = ctx.tagProtos[tag];
    if (proto == null) return;
    vm.fillOnFirstUse([proto], () => _resolvedMember(proto, property));
  }

  void _resolvedMember(JsObject proto, String property) {
    final base = ctx.elementProto.lookup(property);
    if (base is! Accessor) return;
    final atom = arena.atoms.intern(property);
    vm.accessor(
      proto,
      property,
      (thisValue, _) {
        final raw = arena.attribute(_self(thisValue), atom) ?? '';
        if (raw.isEmpty) return raw;
        return UrlParts.resolve(ctx.baseUrl, raw);
      },
      (thisValue, args) {
        final setter = base.setter;
        if (setter == null) return undefined;
        return vm.callFunction(setter, thisValue, args);
      },
    );
  }

  /// `a.href` and the address pieces of `a` and `area`.
  void _addressProperties(int tag, String property) {
    final proto = ctx.tagProtos[tag];
    if (proto == null) return;
    _resolved(tag, property);
    vm.fillOnFirstUse([proto], () => _addressMembers(proto, property));
  }

  void _addressMembers(JsObject proto, String property) {
    final hrefAtom = arena.atoms.intern(property);
    final setHref = ctx.elementProto.lookup('href');

    Uri? uri(int node) {
      final raw = arena.attribute(node, hrefAtom) ?? '';
      final resolved = Uri.tryParse(UrlParts.resolve(ctx.baseUrl, raw));
      if (resolved == null || !resolved.hasScheme) return null;
      return resolved;
    }

    void field(String name, String Function(Uri) read, {bool writable = true}) {
      vm.accessor(
        proto,
        name,
        (thisValue, _) {
          final parsed = uri(_self(thisValue));
          if (parsed == null) {
            return switch (name) {
              'protocol' => ':',
              _ => '',
            };
          }
          return read(parsed);
        },
        switch (writable) {
          false => null,
          true => (thisValue, args) {
            final node = _self(thisValue);
            final current = uri(node);
            if (current == null) return undefined;
            final updated = UrlParts.withPart(
              current,
              name,
              vm.toStringValue(argAt(args, 0)),
            );
            if (updated == null) return undefined;
            final setter = switch (setHref) {
              final Accessor accessor => accessor.setter,
              _ => null,
            };
            if (setter != null) {
              vm.call1(setter, thisValue, UrlParts.href(updated));
            }
            return undefined;
          },
        },
      );
    }

    field('protocol', UrlParts.protocol);
    field('host', UrlParts.host);
    field('hostname', (value) => value.host);
    field('port', UrlParts.port);
    field('pathname', UrlParts.pathname);
    field('search', UrlParts.search);
    field('hash', UrlParts.hash);
    field('origin', UrlParts.origin, writable: false);
    field('username', UrlParts.username, writable: false);
    field('password', UrlParts.password, writable: false);
    vm.method(proto, 'toString', (thisValue, _) {
      final raw = arena.attribute(_self(thisValue), hrefAtom) ?? '';
      return UrlParts.resolve(ctx.baseUrl, raw);
    });
  }

  /// `script.noModule`, `text`, `async`, `defer` and the other reflected
  /// members of `HTMLScriptElement`, and `HTMLScriptElement.supports()`.
  void _script() {
    final proto = ctx.tagProtos[arena.atoms.intern('script')];
    if (proto == null) return;
    _scriptReflected(proto);
    final noModule = arena.atoms.intern('nomodule');
    vm.accessor(
      proto,
      'noModule',
      (thisValue, _) => arena.hasAttribute(_self(thisValue), noModule),
      (thisValue, args) {
        final node = _self(thisValue);
        switch (vm.toBoolean(argAt(args, 0))) {
          case true:
            if (!arena.hasAttribute(node, noModule)) {
              arena.setAttribute(node, noModule, '');
            }
          case false:
            arena.removeAttribute(node, noModule);
        }
        ctx.changed();
        return undefined;
      },
    );
    if (vm.globalObject.lookup('HTMLScriptElement')
        case final JsObject script) {
      const supported = {
        'classic',
        'module',
        'importmap',
        'speculationrules',
        'webbundle',
      };
      vm.method(script, 'supports', (_, args) {
        if (args.isEmpty) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'supports' on 'HTMLScriptElement': "
                '1 argument required, but only 0 present.',
          );
        }
        return supported.contains(vm.toStringValue(args.first));
      }, arity: 1);
    }
  }

  void _scriptReflected(JsObject proto) {
    vm.accessor(
      proto,
      'text',
      (thisValue, _) => arena.textContent(_self(thisValue)),
      (thisValue, args) {
        ctx.setText(_self(thisValue), vm.toStringValue(argAt(args, 0)));
        return undefined;
      },
    );
    void flag(String property, String attribute) {
      final atom = arena.atoms.intern(attribute);
      vm.accessor(
        proto,
        property,
        (thisValue, _) {
          final node = _self(thisValue);
          final forced =
              property == 'async' && ctx.forcedAsyncScripts.contains(node);
          return forced || arena.hasAttribute(node, atom);
        },
        (thisValue, args) {
          final node = _self(thisValue);
          if (property == 'async') ctx.forcedAsyncScripts.remove(node);
          switch (vm.toBoolean(argAt(args, 0))) {
            case true:
              if (!arena.hasAttribute(node, atom)) {
                arena.setAttribute(node, atom, '');
              }
            case false:
              arena.removeAttribute(node, atom);
          }
          ctx.changed();
          return undefined;
        },
      );
    }

    flag('async', 'async');
    flag('defer', 'defer');
    // [allowed] makes the property an enumerated one, which reads as
    // [missing] while the attribute holds anything else.
    void string(
      String property,
      String attribute, {
      String missing = '',
      Set<String>? allowed,
    }) {
      final atom = arena.atoms.intern(attribute);
      vm.accessor(
        proto,
        property,
        (thisValue, _) {
          final value = arena.attribute(_self(thisValue), atom);
          if (value == null) return missing;
          if (allowed == null) return value;
          final known = value.toLowerCase();
          return switch (allowed.contains(known)) {
            true => known,
            false => missing,
          };
        },
        (thisValue, args) {
          arena.setAttribute(
            _self(thisValue),
            atom,
            vm.toStringValue(argAt(args, 0)),
          );
          ctx.changed();
          return undefined;
        },
      );
    }

    string('charset', 'charset');
    string('integrity', 'integrity');
    string(
      'referrerPolicy',
      'referrerpolicy',
      allowed: const {
        'no-referrer',
        'no-referrer-when-downgrade',
        'same-origin',
        'origin',
        'strict-origin',
        'origin-when-cross-origin',
        'strict-origin-when-cross-origin',
        'unsafe-url',
      },
    );
    string('event', 'event');
    string('htmlFor', 'for');
    string(
      'fetchPriority',
      'fetchpriority',
      missing: 'auto',
      allowed: const {'high', 'low', 'auto'},
    );
    final crossOrigin = arena.atoms.intern('crossorigin');
    vm.accessor(
      proto,
      'crossOrigin',
      (thisValue, _) {
        final value = arena.attribute(_self(thisValue), crossOrigin);
        return switch (value?.toLowerCase()) {
          null => null,
          'use-credentials' => 'use-credentials',
          _ => 'anonymous',
        };
      },
      (thisValue, args) {
        final node = _self(thisValue);
        switch (argAt(args, 0)) {
          case null:
            arena.removeAttribute(node, crossOrigin);
          case final value:
            arena.setAttribute(node, crossOrigin, vm.toStringValue(value));
        }
        ctx.changed();
        return undefined;
      },
    );
  }

  /// `template.content`: the template's children, moved into a fragment the
  /// first time script asks so they never take part in layout.
  void _template() {
    final proto = ctx.tagProtos[arena.atoms.intern('template')];
    if (proto == null) return;
    vm.accessor(proto, 'content', (thisValue, _) {
      final node = _self(thisValue);
      return ctx.wrap(contentOf(node));
    });
    vm.fillOnFirstUse([proto], () => _templateMarkup(proto));
  }

  /// Markup set on a template belongs to its contents, not to the template.
  void _templateMarkup(JsObject proto) {
    final inner = ctx.elementProto.lookup('innerHTML');
    if (inner is! Accessor) return;
    vm.accessor(
      proto,
      'innerHTML',
      (thisValue, _) {
        final getter = inner.getter;
        if (getter == null) return '';
        final fragment = ctx.wrap(contentOf(_self(thisValue)));
        return vm.callFunction(getter, fragment, const []);
      },
      (thisValue, args) {
        final setter = inner.setter;
        if (setter == null) return undefined;
        final fragment = ctx.wrap(contentOf(_self(thisValue)));
        return vm.callFunction(setter, fragment, args);
      },
    );
  }

  /// Gives every `<template>` under [root] its content fragment, so its
  /// children stop being children of the document tree.
  void adoptTemplates(int root) {
    final found = <int>[];
    final stack = <int>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (arena.tagAtom[node] == Atoms.template &&
          !arena.templateContents.containsKey(node)) {
        found.add(node);
      }
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        stack.add(child);
        child = arena.nextSiblingIdx[child];
      }
    }
    for (final template in found) {
      adoptTemplates(contentOf(template));
    }
  }

  /// The fragment holding the contents of the `<template>` [node].
  int contentOf(int node) {
    final existing = arena.templateContents[node];
    if (existing != null) return existing;
    final fragment = arena.createElement(_fragmentAtom);
    final children = <int>[];
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      children.add(child);
      child = arena.nextSiblingIdx[child];
    }
    for (final item in children) {
      arena.appendChild(fragment, item);
    }
    return arena.templateContents[node] = fragment;
  }
}
