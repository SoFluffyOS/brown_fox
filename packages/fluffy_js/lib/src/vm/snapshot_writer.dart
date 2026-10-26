import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Tags of the values a constant pool holds, as a snapshot writes them.
abstract final class ConstantTag {
  static const int nullValue = 0;
  static const int trueValue = 1;
  static const int falseValue = 2;
  static const int integer = 3;
  static const int float = 4;
  static const int string = 5;
  static const int bigInt = 6;

  /// A `List<String>`, which some instructions test for by type.
  static const int strings = 7;
  static const int list = 8;

  /// What a compare with undefined, as minified code writes `void 0`, keeps.
  static const int undefinedValue = 9;
}

/// Bits of a template record's flags byte.
abstract final class TemplateFlag {
  static const int compiled = 1;
  static const int isAsync = 2;
  static const int isGenerator = 4;
  static const int strict = 8;
  static const int usesArguments = 16;
}

/// A growing byte buffer in host byte order whose 32-bit arrays start on a
/// multiple of four, so a reader can view them in place.
final class SnapshotBuffer {
  Uint8List _bytes = Uint8List(1 << 12);
  late ByteData _data = ByteData.sublistView(_bytes);
  var length = 0;

  Uint8List takeBytes() => Uint8List.sublistView(_bytes, 0, length);

  void _reserve(int count) {
    if (length + count <= _bytes.length) return;
    var size = _bytes.length * 2;
    while (size < length + count) {
      size *= 2;
    }
    _bytes = Uint8List(size)..setRange(0, length, _bytes);
    _data = ByteData.sublistView(_bytes);
  }

  void u8(int value) {
    _reserve(1);
    _bytes[length++] = value;
  }

  void u32(int value) {
    _reserve(4);
    _data.setUint32(length, value, Endian.host);
    length += 4;
  }

  void i32(int value) {
    _reserve(4);
    _data.setInt32(length, value, Endian.host);
    length += 4;
  }

  void i64(int value) {
    _reserve(8);
    _data.setInt64(length, value, Endian.host);
    length += 8;
  }

  void f64(double value) {
    _reserve(8);
    _data.setFloat64(length, value, Endian.host);
    length += 8;
  }

  void align() {
    final padding = (4 - length % 4) % 4;
    _reserve(padding);
    length += padding;
  }

  void int32s(Int32List values) {
    u32(values.length);
    align();
    final bytes = values.buffer.asUint8List(
      values.offsetInBytes,
      values.lengthInBytes,
    );
    _reserve(bytes.length);
    _bytes.setRange(length, length + bytes.length, bytes);
    length += bytes.length;
  }

  void codeUnits(String text) {
    u32(text.length);
    _reserve(text.length * 2);
    for (var index = 0; index < text.length; index++) {
      _data.setUint16(length, text.codeUnitAt(index), Endian.host);
      length += 2;
    }
    align();
  }
}

/// Writes a template tree: what is compiled in full, and what is still
/// pending as its shape alone. Strings go to a shared table, written apart.
final class SnapshotWriter {
  final SnapshotBuffer tree = SnapshotBuffer();
  final Map<String, int> _strings = {};
  final List<String> strings = [];

  int _string(String text) {
    final known = _strings[text];
    if (known != null) return known;
    strings.add(text);
    return _strings[text] = strings.length - 1;
  }

  /// Writes what the loader needs of [module], or that the code is a
  /// script.
  void unit(ModuleUnit? module) {
    if (module == null) {
      tree.u8(0);
      return;
    }
    tree
      ..u8(1)
      ..u8(switch (module.isAsync) {
        true => 1,
        false => 0,
      })
      ..u32(module.requests.length);
    for (final request in module.requests) {
      tree.u32(_string(request));
    }
    tree.u32(module.reExports.length);
    for (final reExport in module.reExports) {
      tree
        ..u32(_string(reExport.exported))
        ..u32(_string(reExport.imported))
        ..u32(_string(reExport.request));
    }
  }

  /// Writes [template] and the functions inside it. Throws
  /// [UnsupportedError] for a constant no snapshot can hold.
  void template(FunctionTemplate template) {
    final compiled = !template.isPending;
    var flags = 0;
    if (compiled) flags |= TemplateFlag.compiled;
    if (template.isAsync) flags |= TemplateFlag.isAsync;
    if (template.isGenerator) flags |= TemplateFlag.isGenerator;
    if (template.strict) flags |= TemplateFlag.strict;
    if (compiled && template.usesArguments) {
      flags |= TemplateFlag.usesArguments;
    }
    tree
      ..u8(flags)
      ..u8(template.kind.index)
      ..u32(_string(template.name))
      ..i32(template.paramCount)
      ..i32(template.length)
      ..i32(template.sourceStart)
      ..i32(template.sourceEnd)
      ..int32s(template.captures);
    if (!compiled) return;
    tree
      ..i32(template.localCount)
      ..i32(template.maxStack)
      ..i32(template.restIndex)
      ..u32(template.caches.length)
      ..int32s(template.code)
      ..int32s(template.lines)
      ..u32(template.constants.length);
    for (final constant in template.constants) {
      _constant(constant);
    }
    tree.u32(template.functions.length);
    for (final inner in template.functions) {
      this.template(inner);
    }
  }

  void _constant(Object? value) {
    switch (value) {
      case null:
        tree.u8(ConstantTag.nullValue);
      case JsUndefined():
        tree.u8(ConstantTag.undefinedValue);
      case true:
        tree.u8(ConstantTag.trueValue);
      case false:
        tree.u8(ConstantTag.falseValue);
      case final int number:
        tree
          ..u8(ConstantTag.integer)
          ..i64(number);
      case final double number:
        tree
          ..u8(ConstantTag.float)
          ..f64(number);
      case final String text:
        tree
          ..u8(ConstantTag.string)
          ..u32(_string(text));
      case final BigInt number:
        tree
          ..u8(ConstantTag.bigInt)
          ..u32(_string(number.toRadixString(16)));
      case final List<String> texts:
        tree
          ..u8(ConstantTag.strings)
          ..u32(texts.length);
        for (final text in texts) {
          tree.u32(_string(text));
        }
      case final List<Object?> items:
        tree
          ..u8(ConstantTag.list)
          ..u32(items.length);
        items.forEach(_constant);
      default:
        throw UnsupportedError('constant ${value.runtimeType}');
    }
  }
}
