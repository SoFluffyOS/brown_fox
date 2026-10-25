import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/collections.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The controls of one form by name, rebuilt only after the document
/// changed.
final class _FormIndex {
  _FormIndex(this.structure, this.attributes, this.listed, this.byName);

  final int structure;
  final int attributes;
  final List<int> listed;
  final Map<String, List<int>> byName;
}

/// A `<form>` wrapper: `form[0]` and `form.username` reach its controls,
/// ahead of the prototype's own members as in browsers.
final class JsFormNode extends JsDomNode {
  JsFormNode(super.proto, super.id, this.api) {
    propShape = Shape.exotic;
  }

  final FormElementApi api;

  @override
  Object? lookup(String key) {
    final control = api.namedControl(id, key);
    if (!identical(control, missing)) return control;
    return super.lookup(key);
  }

  @override
  bool hasOwn(String key) {
    if (!identical(api.namedControl(id, key), missing)) return true;
    return super.hasOwn(key);
  }
}

/// `HTMLFormElement`, `HTMLFormControlsCollection`, `RadioNodeList`,
/// `HTMLFieldSetElement`, `HTMLLabelElement`, `HTMLOutputElement` and the
/// `form` and `labels` members of the controls.
final class FormElementApi extends ElementApiBase {
  FormElementApi(
    super.ctx,
    super.state,
    this.targets,
    this.dispatch,
    this.validate,
  );

  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  /// Checks the controls of a form, firing `invalid` at each failing one;
  /// returns whether all passed.
  final bool Function(int form) validate;

  late final JsObject _controlsProto;
  late final JsObject _radioListProto;
  final Map<int, JsNodeCollection> _controlLists = {};
  final Map<JsObject, int> _listOwners = Map.identity();
  final Map<int, _FormIndex> _indexes = {};

  late final int _actionAtom = atom('action');
  late final int _novalidateAtom = atom('novalidate');
  late final int _formnovalidateAtom = atom('formnovalidate');

  void install() {
    _controlsProto = JsObject(ctx.htmlCollectionProto)
      ..hidesFromEnumeration = true;
    _radioListProto = JsObject(ctx.nodeListProto)..hidesFromEnumeration = true;
    for (final (name, proto) in [
      ('HTMLFormControlsCollection', _controlsProto),
      ('RadioNodeList', _radioListProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
    }
    _radioList();
    vm.method(_controlsProto, 'namedItem', (thisValue, args) {
      final form = _formOfList(thisValue);
      final found = namedControl(form, text(arg(args, 0)), indexed: false);
      if (identical(found, missing)) return null;
      return found;
    }, arity: 1);
    ctx
      ..formWrapper = ((proto, node) => JsFormNode(proto, node, this))
      ..resetForm = reset
      ..requestSubmit = requestSubmit;
    if (protoOf('form') case final form?) {
      vm.fillOnFirstUse([form], () => _form(form));
    }
    if (protoOf('fieldset') case final fieldset?) {
      vm.fillOnFirstUse([fieldset], () => _fieldset(fieldset));
    }
    if (protoOf('label') case final label?) {
      vm.fillOnFirstUse([label], () => _label(label));
    }
    if (protoOf('output') case final output?) {
      vm.fillOnFirstUse([output], () => _output(output));
    }
    if (protoOf('legend') case final legend?) {
      vm.accessor(legend, 'form', (thisValue, _) {
        final parent = arena.parentIdx[self(thisValue)];
        if (parent == DocumentArena.noNode ||
            arena.tagAtom[parent] != Atoms.fieldset) {
          return null;
        }
        return ctx.wrap(state.formOwner(parent));
      });
    }
    for (final tag in const [
      'input',
      'select',
      'textarea',
      'button',
      'fieldset',
      'output',
      'object',
    ]) {
      if (protoOf(tag) case final proto?) {
        vm.accessor(proto, 'form', (thisValue, _) {
          return ctx.wrap(state.formOwner(self(thisValue)));
        });
      }
    }
    for (final tag in const [
      'input',
      'select',
      'textarea',
      'button',
      'output',
      'meter',
      'progress',
    ]) {
      if (protoOf(tag) case final proto?) {
        vm.accessor(proto, 'labels', (thisValue, _) {
          final node = self(thisValue);
          if (!state.isLabelable(node)) return null;
          return ctx.liveNodeList(() => state.labelsOf(node));
        });
      }
    }
  }

  _FormIndex _index(int form) {
    final cached = _indexes[form];
    final structure = ctx.treeStamp;
    final attributes = arena.attributeVersion;
    if (cached != null &&
        cached.structure == structure &&
        cached.attributes == attributes) {
      return cached;
    }
    final listed = [
      for (final node in state.listedElements(form))
        if (arena.tagAtom[node] != Atoms.input ||
            state.inputType(node) != 'image')
          node,
    ];
    final byName = <String, List<int>>{};
    for (final node in listed) {
      final id = arena.attribute(node, Atoms.idAttr);
      final name = arena.attribute(node, state.nameAtom);
      if (id != null && id.isNotEmpty) (byName[id] ??= []).add(node);
      if (name != null && name.isNotEmpty && name != id) {
        (byName[name] ??= []).add(node);
      }
    }
    return _indexes[form] = _FormIndex(structure, attributes, listed, byName);
  }

  /// The control or controls [form] names [key]: by index, else by id or
  /// name, a `RadioNodeList` when several share it. [missing] for none.
  Object? namedControl(int form, String key, {bool indexed = true}) {
    if (key.isEmpty) return missing;
    final first = key.codeUnitAt(0);
    final isIndex = indexed && first >= 0x30 && first <= 0x39;
    final index = _index(form);
    if (isIndex) {
      final position = int.tryParse(key);
      if (position == null || '$position' != key) return missing;
      if (position >= index.listed.length) return missing;
      return ctx.wrap(index.listed[position]);
    }
    final matches = index.byName[key];
    if (matches == null) return missing;
    if (matches.length == 1) return ctx.wrap(matches.first);
    return JsNodeCollection(
      _radioListProto,
      ctx,
      isHtmlCollection: false,
      items: matches,
    );
  }

  int _formOfList(Object? thisValue) {
    final owner = switch (thisValue) {
      final JsObject list => _listOwners[list],
      _ => null,
    };
    if (owner == null) vm.throwError('TypeError', 'Illegal invocation');
    return owner;
  }

  JsNodeCollection _elements(int form) {
    final existing = _controlLists[form];
    if (existing != null) return existing;
    final list = JsNodeCollection(
      _controlsProto,
      ctx,
      isHtmlCollection: true,
      select: () => _index(form).listed,
    )..namedLookup = ((name) => namedControl(form, name, indexed: false));
    _listOwners[list] = form;
    return _controlLists[form] = list;
  }

  void _radioList() {
    List<int> radios(Object? thisValue) => switch (thisValue) {
      final JsNodeCollection list => [
        for (final node in list.nodes)
          if (arena.tagAtom[node] == Atoms.input &&
              state.inputType(node) == 'radio')
            node,
      ],
      _ => vm.throwError('TypeError', 'Illegal invocation'),
    };
    vm.accessor(
      _radioListProto,
      'value',
      (thisValue, _) {
        for (final radio in radios(thisValue)) {
          if (!state.controls.isChecked(radio)) continue;
          return arena.attribute(radio, Atoms.valueAttr) ?? 'on';
        }
        return '';
      },
      (thisValue, args) {
        final wanted = text(arg(args, 0));
        for (final radio in radios(thisValue)) {
          final value = arena.attribute(radio, Atoms.valueAttr) ?? 'on';
          if (value != wanted) continue;
          state.setChecked(radio, true);
          break;
        }
        return undefined;
      },
    );
  }

  void _form(JsObject proto) {
    vm.accessor(
      proto,
      'elements',
      (thisValue, _) => _elements(self(thisValue)),
    );
    vm.accessor(
      proto,
      'length',
      (thisValue, _) => _index(self(thisValue)).listed.length,
    );
    vm.accessor(
      proto,
      'action',
      (thisValue, _) {
        final raw = arena.attribute(self(thisValue), _actionAtom) ?? '';
        if (raw.isEmpty) return ctx.baseUrl;
        return UrlParts.resolve(ctx.baseUrl, raw);
      },
      (thisValue, args) {
        arena.setAttribute(self(thisValue), _actionAtom, text(arg(args, 0)));
        return undefined;
      },
    );
    reflectKeyword(
      proto,
      'method',
      'method',
      const {'get', 'post', 'dialog'},
      missing: 'get',
    );
    const encodings = {
      'application/x-www-form-urlencoded',
      'multipart/form-data',
      'text/plain',
    };
    for (final property in const ['enctype', 'encoding']) {
      reflectKeyword(
        proto,
        property,
        'enctype',
        encodings,
        missing: 'application/x-www-form-urlencoded',
      );
    }
    reflectKeyword(
      proto,
      'autocomplete',
      'autocomplete',
      const {'on', 'off'},
      missing: 'on',
    );
    reflectString(proto, 'acceptCharset', 'accept-charset');
    reflectString(proto, 'target', 'target');
    reflectString(proto, 'name', 'name');
    reflectString(proto, 'rel', 'rel');
    reflectBoolean(proto, 'noValidate', 'novalidate');
    vm.method(proto, 'submit', (thisValue, _) {
      ctx.onSubmit?.call(self(thisValue));
      return undefined;
    });
    vm.method(proto, 'reset', (thisValue, _) {
      reset(self(thisValue));
      return undefined;
    });
    vm.method(proto, 'requestSubmit', (thisValue, args) {
      final form = self(thisValue);
      final given = arg(args, 0);
      var submitter = DocumentArena.noNode;
      if (given != null && !identical(given, undefined)) {
        submitter = ctx.unwrap(given);
        if (submitter == DocumentArena.noNode || !_isSubmitButton(submitter)) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'requestSubmit' on 'HTMLFormElement': The "
                'specified element is not a submit button.',
          );
        }
        if (state.formOwner(submitter) != form) {
          vm.throwDomError(
            'NotFoundError',
            "Failed to execute 'requestSubmit' on 'HTMLFormElement': The "
                'specified element is not owned by this form element.',
          );
        }
      }
      requestSubmit(form, submitter);
      return undefined;
    });
  }

  bool _isSubmitButton(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.button) return state.buttonType(node) == 'submit';
    if (tag != Atoms.input) return false;
    return switch (state.inputType(node)) {
      'submit' || 'image' => true,
      _ => false,
    };
  }

  /// `form.reset()`: a cancelable `reset` event, then the defaults.
  void reset(int form) {
    final event = targets.make('reset', bubbles: true, cancelable: true);
    dispatch(event, form);
    if (event.defaultPrevented) return;
    state.reset(form);
  }

  /// `form.requestSubmit(submitter)`: checks the controls unless the form
  /// or the submitter opts out, fires `submit`, then hands it to the host.
  void requestSubmit(int form, int submitter) {
    final skipsChecks =
        arena.hasAttribute(form, _novalidateAtom) ||
        (submitter != DocumentArena.noNode &&
            arena.hasAttribute(submitter, _formnovalidateAtom));
    if (!skipsChecks && !validate(form)) return;
    final event = targets.make(
      'submit',
      eventClass: 'SubmitEvent',
      bubbles: true,
      cancelable: true,
      properties: {'submitter': ctx.wrap(submitter)},
    );
    dispatch(event, form);
    if (event.defaultPrevented) return;
    ctx.onSubmit?.call(form);
  }

  void _fieldset(JsObject proto) {
    vm.accessor(proto, 'type', (_, _) => 'fieldset');
    vm.accessor(proto, 'elements', (thisValue, _) {
      final fieldset = self(thisValue);
      return ctx.htmlCollection(
        () => [
          for (final node in ctx.elementsUnder(fieldset))
            if (state.isListed(node)) node,
        ],
      );
    });
  }

  void _label(JsObject proto) {
    vm.accessor(proto, 'control', (thisValue, _) {
      return ctx.wrap(state.labelControl(self(thisValue)));
    });
    vm.accessor(proto, 'form', (thisValue, _) {
      final control = state.labelControl(self(thisValue));
      if (control == DocumentArena.noNode) return null;
      return ctx.wrap(state.formOwner(control));
    });
  }

  void _output(JsObject proto) {
    vm.accessor(proto, 'type', (_, _) => 'output');
    vm.accessor(
      proto,
      'value',
      (thisValue, _) => arena.textContent(self(thisValue)),
      (thisValue, args) {
        final node = self(thisValue);
        state.outputDefaults.putIfAbsent(node, () => arena.textContent(node));
        ctx.setText(node, text(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'defaultValue',
      (thisValue, _) {
        final node = self(thisValue);
        return state.outputDefaults[node] ?? arena.textContent(node);
      },
      (thisValue, args) {
        final node = self(thisValue);
        final value = text(arg(args, 0));
        if (state.outputDefaults.containsKey(node)) {
          state.outputDefaults[node] = value;
          return undefined;
        }
        ctx.setText(node, value);
        return undefined;
      },
    );
    reflectString(proto, 'name', 'name');
  }
}
