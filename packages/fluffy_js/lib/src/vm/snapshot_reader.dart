import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/snapshot_writer.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Builds the script once more from its source, for the functions a snapshot
/// holds only the shape of. Every such function of one snapshot shares the
/// one rebuild, made on the first call of any of them.
final class SourceRebuild {
  SourceRebuild(this._build);

  final FunctionTemplate Function() _build;
  late final FunctionTemplate tree = _build();
}

/// The code of a function a snapshot left pending: the same function in a
/// fresh compile of the source, found by its position in the tree. The
/// compile is deterministic, so the position names the same function.
final class RebuiltCode implements PendingCode {
  RebuiltCode(this._rebuild, this._path);

  final SourceRebuild _rebuild;
  final List<int> _path;

  @override
  void compileInto(FunctionTemplate template) {
    var node = _rebuild.tree;
    for (final index in _path) {
      node.ensureCompiled();
      node = node.functions[index];
    }
    node.ensureCompiled();
    template.adopt(node);
  }
}

/// Reads what a [SnapshotWriter] wrote.
final class SnapshotReader {
  SnapshotReader(this._bytes, this._position, this._source, this._rebuild)
    : _data = ByteData.sublistView(_bytes);

  final Uint8List _bytes;
  final ByteData _data;
  final String _source;
  final SourceRebuild _rebuild;
  int _position;
  List<String> _strings = const [];

  int get position => _position;

  int u8() => _bytes[_position++];

  int u32() {
    final value = _data.getUint32(_position, Endian.host);
    _position += 4;
    return value;
  }

  int i32() {
    final value = _data.getInt32(_position, Endian.host);
    _position += 4;
    return value;
  }

  int _i64() {
    final value = _data.getInt64(_position, Endian.host);
    _position += 8;
    return value;
  }

  double _f64() {
    final value = _data.getFloat64(_position, Endian.host);
    _position += 8;
    return value;
  }

  void _align() => _position += (4 - _position % 4) % 4;

  Int32List _int32s() {
    final count = u32();
    _align();
    final view = _bytes.buffer.asInt32List(
      _bytes.offsetInBytes + _position,
      count,
    );
    _position += count * 4;
    // A copy, not the view: the interpreter loop then reads one kind of
    // list, where a view among its code arrays costs every instruction a
    // type check and the JIT its optimized loop.
    return Int32List(count)..setAll(0, view);
  }

  /// Reads the string table of [count] entries.
  void strings(int count) {
    _strings = List<String>.generate(count, (_) {
      final length = u32();
      final units = _bytes.buffer.asUint16List(
        _bytes.offsetInBytes + _position,
        length,
      );
      _position += length * 2;
      _align();
      return String.fromCharCodes(units);
    }, growable: false);
  }

  /// The module a [SnapshotWriter.unit] described, or `null` for a script.
  /// Its function has no syntax tree; the wrapper comes compiled.
  ModuleUnit? unit() {
    if (u8() == 0) return null;
    final isAsync = u8() == 1;
    final requests = List<String>.generate(u32(), (_) => _strings[u32()]);
    final reExports = List<ReExport>.generate(
      u32(),
      (_) => ReExport(_strings[u32()], _strings[u32()], _strings[u32()]),
    );
    final function = FunctionNode(
      name: '',
      params: const [],
      body: const [],
      kind: FunctionKind.normal,
    );
    return ModuleUnit(function, requests, reExports, isAsync);
  }

  FunctionTemplate template(List<int> path) {
    final flags = u8();
    final kind = FunctionKindCode.values[u8()];
    final name = _strings[u32()];
    final paramCount = i32();
    final length = i32();
    final sourceStart = i32();
    final sourceEnd = i32();
    final captures = _int32s();
    final isAsync = flags & TemplateFlag.isAsync != 0;
    final isGenerator = flags & TemplateFlag.isGenerator != 0;
    final strict = flags & TemplateFlag.strict != 0;
    if (flags & TemplateFlag.compiled == 0) {
      return FunctionTemplate.pending(
        name: name,
        paramCount: paramCount,
        length: length,
        captures: captures,
        kind: kind,
        isAsync: isAsync,
        isGenerator: isGenerator,
        strict: strict,
        sourceBase: _source,
        sourceStart: sourceStart,
        sourceEnd: sourceEnd,
        pending: RebuiltCode(_rebuild, path),
      );
    }
    final localCount = i32();
    final maxStack = i32();
    final restIndex = i32();
    final siteCount = u32();
    final code = _int32s();
    final lines = _int32s();
    final constants = List<Object?>.generate(
      u32(),
      (_) => _constant(),
      growable: false,
    );
    final functionCount = u32();
    final functions = List<FunctionTemplate>.generate(
      functionCount,
      (index) => template([...path, index]),
      growable: false,
    );
    return FunctionTemplate(
      name: name,
      code: code,
      constants: constants,
      functions: functions,
      paramCount: paramCount,
      length: length,
      localCount: localCount,
      maxStack: maxStack,
      captures: captures,
      kind: kind,
      isAsync: isAsync,
      isGenerator: isGenerator,
      usesArguments: flags & TemplateFlag.usesArguments != 0,
      restIndex: restIndex,
      lines: lines,
      strict: strict,
      sourceBase: _source,
      sourceStart: sourceStart,
      sourceEnd: sourceEnd,
      siteCount: siteCount,
    );
  }

  Object? _constant() {
    final tag = u8();
    return switch (tag) {
      ConstantTag.nullValue => null,
      ConstantTag.undefinedValue => undefined,
      ConstantTag.trueValue => true,
      ConstantTag.falseValue => false,
      ConstantTag.integer => _i64(),
      ConstantTag.float => _f64(),
      ConstantTag.string => _strings[u32()],
      ConstantTag.bigInt => BigInt.parse(_strings[u32()], radix: 16),
      ConstantTag.strings => List<String>.generate(
        u32(),
        (_) => _strings[u32()],
        growable: false,
      ),
      ConstantTag.list => List<Object?>.generate(
        u32(),
        (_) => _constant(),
        growable: false,
      ),
      _ => throw FormatException('constant tag $tag'),
    };
  }
}
