import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/url_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `Headers` object: names are kept lowercase, in the order added.
final class JsHeaders extends JsObject {
  JsHeaders(super.proto);

  final List<(String, String)> entries = [];

  @override
  String get className => 'Headers';

  String? get(String name) {
    final key = name.toLowerCase();
    final values = [
      for (final entry in entries)
        if (entry.$1 == key) entry.$2,
    ];
    if (values.isEmpty) return null;
    return values.join(', ');
  }

  void append(String name, String value) =>
      entries.add((name.toLowerCase(), value.trim()));

  void set(String name, String value) {
    final key = name.toLowerCase();
    entries.removeWhere((entry) => entry.$1 == key);
    entries.add((key, value.trim()));
  }

  void remove(String name) {
    final key = name.toLowerCase();
    entries.removeWhere((entry) => entry.$1 == key);
  }

  bool contains(String name) {
    final key = name.toLowerCase();
    return entries.any((entry) => entry.$1 == key);
  }

  /// Name and combined value pairs sorted by name, as iteration shows them.
  List<(String, String)> sorted() {
    final names = {for (final entry in entries) entry.$1}.toList()..sort();
    final out = <(String, String)>[];
    for (final name in names) {
      if (name == 'set-cookie') {
        for (final entry in entries) {
          if (entry.$1 == name) out.add(entry);
        }
        continue;
      }
      out.add((name, get(name) ?? ''));
    }
    return out;
  }

  Map<String, String> toMap() => {
    for (final entry in sorted()) entry.$1: entry.$2,
  };
}

/// A `Blob`, with `File` as a subclass that adds a name.
base class JsBlob extends JsObject {
  JsBlob(super.proto, this.bytes, this.type);

  Uint8List bytes;
  String type;

  @override
  String get className => 'Blob';
}

final class JsFile extends JsBlob {
  JsFile(super.proto, super.bytes, super.type, this.name, this.lastModified);

  final String name;
  final int lastModified;

  @override
  String get className => 'File';
}

/// `FormData`: ordered names with string or file values.
final class JsFormData extends JsObject {
  JsFormData(super.proto);

  final List<(String, Object)> entries = [];

  @override
  String get className => 'FormData';
}

/// What `extractBody` found: the bytes and the content type they imply.
typedef BodyData = ({Uint8List bytes, String? contentType});

/// `Headers`, `Blob`, `File` and `FormData`, and how bodies of any kind turn
/// into bytes.
final class NetworkData {
  NetworkData(this.ctx);

  final DomContext ctx;

  late final JsObject headersProto;
  late final JsObject blobProto;
  late final JsObject fileProto;
  late final JsObject formDataProto;
  late final JsObject headersIteratorProto;

  Interpreter get vm => ctx.vm;

  /// Blob objects by `blob:` URL.
  final Map<String, JsBlob> blobUrls = {};

  JsHeaders newHeaders([Map<String, String> from = const {}]) {
    final headers = JsHeaders(headersProto);
    from.forEach(headers.append);
    return headers;
  }

  JsBlob newBlob(Uint8List bytes, String type) =>
      JsBlob(blobProto, bytes, type);

  String registerBlobUrl(JsBlob blob) {
    final origin = switch (Uri.tryParse(ctx.baseUrl)) {
      final Uri uri when uri.hasAuthority && uri.scheme.startsWith('http') =>
        '${uri.scheme}://${uri.authority}',
      _ => 'null',
    };
    final url = 'blob:$origin/${_uuid()}';
    blobUrls[url] = blob;
    return url;
  }

  final math.Random _random = math.Random();

  String _uuid() {
    String hex(int count) => List.generate(
      count,
      (_) => _random.nextInt(16).toRadixString(16),
    ).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-${hex(4)}-${hex(12)}';
  }

  // ───────────── bodies ─────────────

  /// Bytes and content type for a `fetch` or `Response` body [init].
  BodyData? extractBody(Object? init) {
    switch (init) {
      case null:
        return null;
      case final String text:
        return (
          bytes: Uint8List.fromList(utf8.encode(text)),
          contentType: 'text/plain;charset=UTF-8',
        );
      case final JsSearchParams params:
        return (
          bytes: Uint8List.fromList(utf8.encode(params.serialize())),
          contentType: 'application/x-www-form-urlencoded;charset=UTF-8',
        );
      case final JsBlob blob:
        return (
          bytes: blob.bytes,
          contentType: switch (blob.type.isEmpty) {
            true => null,
            false => blob.type,
          },
        );
      case final JsFormData form:
        return _multipart(form);
    }
    if (identical(init, undefined)) return null;
    final binary = vm.bytesOfBinary(init);
    if (binary != null) {
      return (bytes: Uint8List.fromList(binary), contentType: null);
    }
    return (
      bytes: Uint8List.fromList(utf8.encode(vm.toStringValue(init))),
      contentType: 'text/plain;charset=UTF-8',
    );
  }

  BodyData _multipart(JsFormData form) {
    final boundary = '----FluffyFormBoundary${_uuid().replaceAll('-', '')}';
    final out = BytesBuilder();
    void write(String text) => out.add(utf8.encode(text));
    for (final (name, value) in form.entries) {
      write('--$boundary\r\n');
      final escaped = _quote(name);
      switch (value) {
        case final JsFile file:
          write(
            'Content-Disposition: form-data; name="$escaped"; filename="${_quote(file.name)}"\r\n',
          );
          write(
            'Content-Type: ${switch (file.type.isEmpty) {
              true => 'application/octet-stream',
              false => file.type,
            }}\r\n\r\n',
          );
          out.add(file.bytes);
        case final JsBlob blob:
          write(
            'Content-Disposition: form-data; name="$escaped"; filename="blob"\r\n',
          );
          write(
            'Content-Type: ${switch (blob.type.isEmpty) {
              true => 'application/octet-stream',
              false => blob.type,
            }}\r\n\r\n',
          );
          out.add(blob.bytes);
        default:
          write('Content-Disposition: form-data; name="$escaped"\r\n\r\n');
          write('$value');
      }
      write('\r\n');
    }
    write('--$boundary--\r\n');
    return (
      bytes: out.toBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
    );
  }

  static String _quote(String text) => text
      .replaceAll('"', '%22')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A');

  /// Parses a form body of [type] into a `FormData`, or throws.
  JsFormData parseFormData(Uint8List bytes, String type) {
    final form = JsFormData(formDataProto);
    final lower = type.toLowerCase();
    if (lower.contains('application/x-www-form-urlencoded')) {
      final text = utf8.decode(bytes, allowMalformed: true);
      for (final pair in text.split('&')) {
        if (pair.isEmpty) continue;
        final at = pair.indexOf('=');
        final name = switch (at < 0) {
          true => pair,
          false => pair.substring(0, at),
        };
        final value = switch (at < 0) {
          true => '',
          false => pair.substring(at + 1),
        };
        form.entries.add((
          Uri.decodeQueryComponent(name),
          Uri.decodeQueryComponent(value),
        ));
      }
      return form;
    }
    final match = RegExp(r'boundary=("?)([^";]+)\1').firstMatch(type);
    if (!lower.contains('multipart/form-data') || match == null) {
      vm.throwError('TypeError', 'Could not parse content as FormData.');
    }
    final boundary = latin1.encode('--${match.group(2)}');
    var index = _find(bytes, boundary, 0);
    while (index >= 0) {
      final start = index + boundary.length;
      if (start + 1 < bytes.length &&
          bytes[start] == 0x2D &&
          bytes[start + 1] == 0x2D) {
        break;
      }
      final next = _find(bytes, boundary, start);
      if (next < 0) break;
      var partStart = start;
      if (bytes[partStart] == 0x0D) partStart += 2;
      var partEnd = next;
      if (partEnd >= 2) partEnd -= 2;
      final split = _find(bytes, latin1.encode('\r\n\r\n'), partStart);
      if (split >= 0 && split < partEnd) {
        final head = latin1.decode(bytes.sublist(partStart, split));
        final body = Uint8List.sublistView(bytes, split + 4, partEnd);
        final name = RegExp(r'name="([^"]*)"').firstMatch(head)?.group(1) ?? '';
        final file = RegExp(r'filename="([^"]*)"').firstMatch(head)?.group(1);
        final partType =
            RegExp(
              r'Content-Type:\s*([^\r\n]+)',
              caseSensitive: false,
            ).firstMatch(head)?.group(1) ??
            '';
        if (file != null) {
          form.entries.add((
            name,
            JsFile(
              fileProto,
              Uint8List.fromList(body),
              partType,
              file,
              DateTime.now().millisecondsSinceEpoch,
            ),
          ));
        } else {
          form.entries.add((name, utf8.decode(body, allowMalformed: true)));
        }
      }
      index = next;
    }
    return form;
  }

  static int _find(Uint8List haystack, List<int> needle, int from) {
    final last = haystack.length - needle.length;
    outer:
    for (var index = from; index <= last; index++) {
      for (var offset = 0; offset < needle.length; offset++) {
        if (haystack[index + offset] != needle[offset]) continue outer;
      }
      return index;
    }
    return -1;
  }

  // ───────────── installation ─────────────

  void install() {
    _installHeaders();
    _installBlob();
    _installFormData();
  }

  JsHeaders _headersSelf(Object? value) {
    if (value is JsHeaders) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void fillHeaders(JsHeaders headers, Object? init) {
    switch (init) {
      case final JsHeaders other:
        for (final entry in other.entries) {
          headers.append(entry.$1, entry.$2);
        }
      case final JsArray pairs:
        for (final pair in pairs.list) {
          final items = vm.listFrom(pair);
          if (items.length != 2) {
            vm.throwError(
              'TypeError',
              "Failed to construct 'Headers': Invalid value",
            );
          }
          headers.append(
            vm.toStringValue(items[0]),
            vm.toStringValue(items[1]),
          );
        }
      case final JsObject record:
        for (final key in record.ownKeys()) {
          headers.append(key, vm.toStringValue(vm.getProp(record, key)));
        }
    }
  }

  void _installHeaders() {
    headersProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Headers',
      headersProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Headers': Please use the 'new' operator.",
      ),
      (args, target) {
        final headers = JsHeaders(vm.prototypeFor(target, headersProto));
        fillHeaders(headers, argAt(args, 0));
        return headers;
      },
    );
    vm.fillOnFirstUse([headersProto], () {
      String name(List<Object?> args) => vm.toStringValue(argAt(args, 0));
      vm.method(headersProto, 'append', (thisValue, args) {
        _headersSelf(
          thisValue,
        ).append(name(args), vm.toStringValue(argAt(args, 1)));
        return undefined;
      }, arity: 2);
      vm.method(headersProto, 'set', (thisValue, args) {
        _headersSelf(
          thisValue,
        ).set(name(args), vm.toStringValue(argAt(args, 1)));
        return undefined;
      }, arity: 2);
      vm.method(headersProto, 'delete', (thisValue, args) {
        _headersSelf(thisValue).remove(name(args));
        return undefined;
      }, arity: 1);
      vm.method(
        headersProto,
        'get',
        (thisValue, args) => _headersSelf(thisValue).get(name(args)),
        arity: 1,
      );
      vm.method(
        headersProto,
        'has',
        (thisValue, args) => _headersSelf(thisValue).contains(name(args)),
        arity: 1,
      );
      vm.method(headersProto, 'getSetCookie', (thisValue, _) {
        return vm.newArray([
          for (final entry in _headersSelf(thisValue).entries)
            if (entry.$1 == 'set-cookie') entry.$2,
        ]);
      });
      vm.method(headersProto, 'forEach', (thisValue, args) {
        final callback = argAt(args, 0);
        if (callback is! JsFunction) {
          vm.throwError(
            'TypeError',
            'Failed to execute \'forEach\' on \'Headers\': parameter 1 is not of type \'Function\'.',
          );
        }
        for (final entry in _headersSelf(thisValue).sorted()) {
          vm.call3(callback, argAt(args, 1), entry.$2, entry.$1, thisValue);
        }
        return undefined;
      }, arity: 1);
      JsObject iterate(
        Object? thisValue,
        Object? Function((String, String)) pick,
      ) {
        final items = [
          for (final entry in _headersSelf(thisValue).sorted()) pick(entry),
        ];
        return vm.listIterator(items);
      }

      vm.method(
        headersProto,
        'keys',
        (thisValue, _) => iterate(thisValue, (e) => e.$1),
      );
      vm.method(
        headersProto,
        'values',
        (thisValue, _) => iterate(thisValue, (e) => e.$2),
      );
      vm.method(
        headersProto,
        'entries',
        (thisValue, _) => iterate(thisValue, (e) => vm.newArray([e.$1, e.$2])),
      );
      vm.method(
        headersProto,
        '@@iterator',
        (thisValue, _) => iterate(thisValue, (e) => vm.newArray([e.$1, e.$2])),
      );
      headersProto.put('@@toStringTag', 'Headers');
    });
  }

  JsBlob _blobSelf(Object? value) {
    if (value is JsBlob) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  /// Joins `Blob` constructor [parts] into bytes.
  Uint8List joinParts(Object? parts) {
    final out = BytesBuilder();
    if (identical(parts, undefined)) return out.toBytes();
    if (parts is! JsObject) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'Blob': The provided value cannot be converted to a sequence.",
      );
    }
    for (final part in vm.listFrom(parts)) {
      switch (part) {
        case final JsBlob blob:
          out.add(blob.bytes);
        case final String text:
          out.add(utf8.encode(text));
        default:
          final binary = vm.bytesOfBinary(part);
          if (binary != null) {
            out.add(binary);
          } else {
            out.add(utf8.encode(vm.toStringValue(part)));
          }
      }
    }
    return out.toBytes();
  }

  String _blobType(Object? options) {
    if (options is! JsObject) return '';
    final type = vm.getProp(options, 'type');
    if (identical(type, undefined)) return '';
    return vm.toStringValue(type).toLowerCase();
  }

  void _installBlob() {
    blobProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    fileProto = JsObject(blobProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Blob',
      blobProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Blob': Please use the 'new' operator.",
      ),
      (args, target) => JsBlob(
        vm.prototypeFor(target, blobProto),
        joinParts(argAt(args, 0)),
        _blobType(argAt(args, 1)),
      ),
    );
    vm.defineConstructor(
      'File',
      fileProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'File': Please use the 'new' operator.",
      ),
      (args, target) {
        if (args.length < 2) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'File': 2 arguments required, but only ${args.length} present.",
          );
        }
        final options = argAt(args, 2);
        final modified = switch (options) {
          final JsObject object => switch (vm.getProp(object, 'lastModified')) {
            final num value => value.toInt(),
            _ => DateTime.now().millisecondsSinceEpoch,
          },
          _ => DateTime.now().millisecondsSinceEpoch,
        };
        return JsFile(
          vm.prototypeFor(target, fileProto),
          joinParts(argAt(args, 0)),
          _blobType(options),
          vm.toStringValue(argAt(args, 1)),
          modified,
        );
      },
      arity: 2,
    );
    vm.fillOnFirstUse([blobProto, fileProto], () {
      vm.accessor(
        blobProto,
        'size',
        (thisValue, _) => _blobSelf(thisValue).bytes.length,
      );
      vm.accessor(
        blobProto,
        'type',
        (thisValue, _) => _blobSelf(thisValue).type,
      );
      vm.accessor(fileProto, 'name', (thisValue, _) {
        final value = thisValue;
        if (value is JsFile) return value.name;
        return '';
      });
      vm.accessor(fileProto, 'lastModified', (thisValue, _) {
        final value = thisValue;
        if (value is JsFile) return value.lastModified;
        return 0;
      });
      vm.accessor(fileProto, 'webkitRelativePath', (_, _) => '');
      vm.method(blobProto, 'slice', (thisValue, args) {
        final blob = _blobSelf(thisValue);
        final length = blob.bytes.length;
        final start = vm.relativeIndex(argAt(args, 0), length, 0);
        final end = vm.relativeIndex(argAt(args, 1), length, length);
        final slice = switch (end > start) {
          true => Uint8List.sublistView(blob.bytes, start, end),
          false => Uint8List(0),
        };
        final type = switch (argAt(args, 2)) {
          final value when identical(value, undefined) => '',
          final value => vm.toStringValue(value).toLowerCase(),
        };
        return JsBlob(blobProto, Uint8List.fromList(slice), type);
      }, arity: 2);
      vm.method(
        blobProto,
        'text',
        (thisValue, _) => vm.promiseResolveValue(
          utf8.decode(_blobSelf(thisValue).bytes, allowMalformed: true),
        ),
      );
      vm.method(
        blobProto,
        'arrayBuffer',
        (thisValue, _) => vm.promiseResolveValue(
          vm.newArrayBuffer(Uint8List.fromList(_blobSelf(thisValue).bytes)),
        ),
      );
      vm.method(
        blobProto,
        'bytes',
        (thisValue, _) => vm.promiseResolveValue(
          vm.newUint8Array(Uint8List.fromList(_blobSelf(thisValue).bytes)),
        ),
      );
      blobProto.put('@@toStringTag', 'Blob');
      fileProto.put('@@toStringTag', 'File');
    });
  }

  JsFormData _formSelf(Object? value) {
    if (value is JsFormData) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  Object _formValue(Object? value, [Object? fileName]) {
    if (value is JsBlob) {
      if (value is JsFile && identical(fileName, undefined)) return value;
      final name = switch (fileName) {
        final v when identical(v, undefined) => 'blob',
        final v => vm.toStringValue(v),
      };
      final modified = switch (value) {
        final JsFile file => file.lastModified,
        _ => DateTime.now().millisecondsSinceEpoch,
      };
      return JsFile(fileProto, value.bytes, value.type, name, modified);
    }
    return vm.toStringValue(value);
  }

  /// The controls of the `<form>` node [form] as name and value pairs.
  /// `new FormData(form, submitter)`: the submit button's own entry.
  void _addSubmitter(JsFormData out, int form, JsDomNode submitter) {
    final type = vm.toStringValue(vm.getProp(submitter, 'type'));
    final submits = type == 'submit' || type == 'image';
    if (!submits) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'FormData': The specified element is not a "
            'submit button.',
      );
    }
    final owner = vm.getProp(submitter, 'form');
    if (!identical(owner, ctx.wrap(form))) {
      vm.throwDomError(
        'NotFoundError',
        "Failed to construct 'FormData': The specified element is not owned "
            'by this form element.',
      );
    }
    final name = vm.toStringValue(vm.getProp(submitter, 'name'));
    if (name.isEmpty) return;
    out.entries.add((name, vm.toStringValue(vm.getProp(submitter, 'value'))));
  }

  /// The entries a form-associated custom element submits: the value it
  /// set, under its name, or the entries of the `FormData` it set.
  void _addCustomControl(
    JsFormData out,
    FormControls forms,
    int node,
    int form,
  ) {
    final arena = ctx.arena;
    if (forms.isDisabled(node) || forms.formOwner(node) != form) return;
    switch (arena.internals.formValue(node)) {
      case final List<(String, Object)> pairs:
        out.entries.addAll(pairs);
      case final Object value:
        final name = arena.attribute(node, forms.nameAtom) ?? '';
        if (name.isEmpty) return;
        out.entries.add((name, value));
      case null:
        return;
    }
  }

  void collectForm(JsFormData out, int form) {
    final arena = ctx.arena;
    final forms = FormControls(arena);
    for (final node in ctx.elementsUnder(form)) {
      if (arena.internals.isFormAssociated(node)) {
        _addCustomControl(out, forms, node, form);
        continue;
      }
      final tag = arena.atoms.resolve(arena.tagAtom[node]);
      if (tag != 'input' && tag != 'select' && tag != 'textarea') continue;
      final wrapper = ctx.wrap(node);
      if (wrapper is! JsObject) continue;
      if (vm.toBoolean(vm.getProp(wrapper, 'disabled'))) continue;
      final name = vm.toStringValue(vm.getProp(wrapper, 'name'));
      if (name.isEmpty) continue;
      if (tag == 'input') {
        final type = vm
            .toStringValue(vm.getProp(wrapper, 'type'))
            .toLowerCase();
        if (const [
          'submit',
          'button',
          'image',
          'reset',
          'file',
        ].contains(type)) {
          continue;
        }
        if ((type == 'checkbox' || type == 'radio') &&
            !vm.toBoolean(vm.getProp(wrapper, 'checked'))) {
          continue;
        }
        var value = vm.toStringValue(vm.getProp(wrapper, 'value'));
        if ((type == 'checkbox' || type == 'radio') && value.isEmpty) {
          value = 'on';
        }
        out.entries.add((name, value));
        continue;
      }
      if (tag == 'select') {
        final options = vm.getProp(wrapper, 'options');
        for (final option in vm.listFrom(options)) {
          if (option is! JsObject) continue;
          if (vm.toBoolean(vm.getProp(option, 'selected')) &&
              !vm.toBoolean(vm.getProp(option, 'disabled'))) {
            out.entries.add((
              name,
              vm.toStringValue(vm.getProp(option, 'value')),
            ));
          }
        }
        continue;
      }
      out.entries.add((name, vm.toStringValue(vm.getProp(wrapper, 'value'))));
    }
  }

  void _installFormData() {
    formDataProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'FormData',
      formDataProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'FormData': Please use the 'new' operator.",
      ),
      (args, target) {
        final form = JsFormData(vm.prototypeFor(target, formDataProto));
        final source = argAt(args, 0);
        if (source is JsDomNode) {
          collectForm(form, source.id);
          final submitter = argAt(args, 1);
          if (submitter is JsDomNode) _addSubmitter(form, source.id, submitter);
          ctx.onFormData?.call(source.id, form);
        }
        return form;
      },
    );
    vm.fillOnFirstUse([formDataProto], () {
      String name(List<Object?> args) => vm.toStringValue(argAt(args, 0));
      vm.method(formDataProto, 'append', (thisValue, args) {
        _formSelf(
          thisValue,
        ).entries.add((name(args), _formValue(argAt(args, 1), argAt(args, 2))));
        return undefined;
      }, arity: 2);
      vm.method(formDataProto, 'set', (thisValue, args) {
        final form = _formSelf(thisValue);
        final key = name(args);
        final value = _formValue(argAt(args, 1), argAt(args, 2));
        final at = form.entries.indexWhere((entry) => entry.$1 == key);
        if (at < 0) {
          form.entries.add((key, value));
          return undefined;
        }
        form.entries[at] = (key, value);
        var index = at + 1;
        while (index < form.entries.length) {
          if (form.entries[index].$1 == key) {
            form.entries.removeAt(index);
          } else {
            index++;
          }
        }
        return undefined;
      }, arity: 2);
      vm.method(formDataProto, 'delete', (thisValue, args) {
        final key = name(args);
        _formSelf(thisValue).entries.removeWhere((entry) => entry.$1 == key);
        return undefined;
      }, arity: 1);
      vm.method(formDataProto, 'get', (thisValue, args) {
        final key = name(args);
        for (final entry in _formSelf(thisValue).entries) {
          if (entry.$1 == key) return entry.$2;
        }
        return null;
      }, arity: 1);
      vm.method(formDataProto, 'getAll', (thisValue, args) {
        final key = name(args);
        return vm.newArray([
          for (final entry in _formSelf(thisValue).entries)
            if (entry.$1 == key) entry.$2,
        ]);
      }, arity: 1);
      vm.method(formDataProto, 'has', (thisValue, args) {
        final key = name(args);
        return _formSelf(thisValue).entries.any((entry) => entry.$1 == key);
      }, arity: 1);
      vm.method(formDataProto, 'forEach', (thisValue, args) {
        final callback = argAt(args, 0);
        if (callback is! JsFunction) return undefined;
        for (final entry in List.of(_formSelf(thisValue).entries)) {
          vm.call3(callback, argAt(args, 1), entry.$2, entry.$1, thisValue);
        }
        return undefined;
      }, arity: 1);
      JsObject iterate(
        Object? thisValue,
        Object? Function((String, Object)) pick,
      ) => vm.listIterator([
        for (final entry in _formSelf(thisValue).entries) pick(entry),
      ]);
      vm.method(
        formDataProto,
        'keys',
        (thisValue, _) => iterate(thisValue, (e) => e.$1),
      );
      vm.method(
        formDataProto,
        'values',
        (thisValue, _) => iterate(thisValue, (e) => e.$2),
      );
      vm.method(
        formDataProto,
        'entries',
        (thisValue, _) => iterate(thisValue, (e) => vm.newArray([e.$1, e.$2])),
      );
      vm.method(
        formDataProto,
        '@@iterator',
        (thisValue, _) => iterate(thisValue, (e) => vm.newArray([e.$1, e.$2])),
      );
      formDataProto.put('@@toStringTag', 'FormData');
    });
  }
}
