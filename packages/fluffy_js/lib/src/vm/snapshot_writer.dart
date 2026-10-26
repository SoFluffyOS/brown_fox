import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/property_cache.dart';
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

/// How a snapshot packs a property cache seed's shape and slot in one word.
abstract final class SeedWord {
  static const int slotBits = 10;

  /// The low bits of an object literal's addition, which has no slot.
  static const int define = (1 << slotBits) - 1;

  /// The highest shape index a word holds.
  static const int maxShape = (1 << (31 - slotBits)) - 1;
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

  /// Shapes the seeds of the tree refer to, by their index in the table.
  final Map<Shape, int> _shapes = Map.identity();

  /// Writes the table of every shape the property cache seeds of [root] and
  /// the functions inside it refer to, each as its parent's index (or the
  /// kind of the root it starts from) and its key, parents first, so a
  /// reader can build them again by adding the keys.
  void shapes(FunctionTemplate root) {
    final ordered = <Shape>[];
    final chain = <Shape>[];
    void add(Shape shape) {
      chain.clear();
      Shape? cursor = shape;
      while (cursor != null && !_shapes.containsKey(cursor)) {
        if (cursor.parent == null) break;
        chain.add(cursor);
        cursor = cursor.parent;
      }
      final startsAtRoot =
          cursor == null ||
          _shapes.containsKey(cursor) ||
          identical(cursor, Shape.root(cursor.kind));
      if (!startsAtRoot) return;
      for (final link in chain.reversed) {
        _shapes[link] = ordered.length;
        ordered.add(link);
      }
    }

    final pending = [root];
    while (pending.isNotEmpty) {
      final template = pending.removeLast();
      if (template.isPending) continue;
      pending.addAll(template.functions);
      for (final seed in template.seeds ?? const <PropertyCache?>[]) {
        if (_seededShape(seed) case final shape?) add(shape);
      }
    }
    tree.u32(ordered.length);
    for (final shape in ordered) {
      final parent = shape.parent;
      final parentRef = switch (_shapes[parent]) {
        final int index => index,
        null => -1 - (parent?.kind ?? 0),
      };
      tree
        ..i32(parentRef)
        ..u32(_string(shape.key ?? ''));
    }
  }

  /// The shape a seed is written by: the receiver's for an own property,
  /// the one after the addition for an object literal's.
  static Shape? _seededShape(PropertyCache? seed) => switch (seed) {
    null => null,
    PropertyCache(added: final Shape after) => after,
    PropertyCache(:final shape) => shape,
  };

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
    _seeds(template);
    tree.u32(template.functions.length);
    for (final inner in template.functions) {
      this.template(inner);
    }
  }

  /// The seeds of [template] as pairs: the site, then the shape's index in
  /// the table shifted past [SeedWord.slotBits] bits that hold the own
  /// property's slot or [SeedWord.define].
  void _seeds(FunctionTemplate template) {
    final words = <int>[];
    final seeds = template.seeds ?? const <PropertyCache?>[];
    for (var site = 0; site < seeds.length; site++) {
      final seed = seeds[site];
      final shape = _seededShape(seed);
      if (seed == null || shape == null) continue;
      final index = _shapes[shape];
      if (index == null || index > SeedWord.maxShape) continue;
      final low = switch (seed.added) {
        null => seed.slot,
        _ => SeedWord.define,
      };
      final fits = seed.added != null || (low >= 0 && low < SeedWord.define);
      if (!fits) continue;
      words
        ..add(site)
        ..add(index << SeedWord.slotBits | low);
    }
    tree.int32s(Int32List.fromList(words));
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
