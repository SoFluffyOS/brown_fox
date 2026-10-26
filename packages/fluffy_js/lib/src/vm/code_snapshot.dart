import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/parser/parser_export.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/snapshot_reader.dart';
import 'package:fluffy_js/src/vm/snapshot_writer.dart';

/// Compiled script code as bytes, for a host that keeps it between runs.
///
/// A snapshot holds the functions compiled so far in full and the rest by
/// their shape; those compile on their first call from a fresh, lazy parse of
/// the source. It is only valid for the engine that wrote it, which [format]
/// tells apart.
abstract final class CodeSnapshot {
  static const int _magic = 0x534a4642;

  /// Bumped when the byte layout or the meaning of an instruction changes in
  /// a way the probe compile below would not show.
  static const int _layout = 5;

  static const int _headerBytes = 24;

  /// Identifies the bytecode this engine writes: the layout version mixed
  /// with the code a fixed probe script compiles to, so a change in the
  /// compiler's output retires every older snapshot by itself.
  static final int format = _fingerprint();

  /// The bytes of [template], a script compiled from [source] or the
  /// wrapper of [module], or `null` when it holds a constant no snapshot can
  /// keep.
  static Uint8List? encode(
    FunctionTemplate template,
    String source, {
    ModuleUnit? module,
  }) {
    final writer = SnapshotWriter()
      ..unit(module)
      ..shapes(template);
    try {
      writer.template(template);
    } on UnsupportedError {
      return null;
    }
    final strings = SnapshotBuffer();
    for (final text in writer.strings) {
      strings.codeUnits(text);
    }
    final header = SnapshotBuffer()
      ..u32(_magic)
      ..u32(format)
      ..u32(source.length)
      ..u32(sourceCheck(source))
      ..u32(writer.strings.length)
      ..u32(strings.length);
    final head = header.takeBytes();
    final table = strings.takeBytes();
    final body = writer.tree.takeBytes();
    return Uint8List(head.length + table.length + body.length)
      ..setRange(0, head.length, head)
      ..setRange(head.length, head.length + table.length, table)
      ..setRange(
        head.length + table.length,
        head.length + table.length + body.length,
        body,
      );
  }

  /// The script or module [bytes] hold, for [source], or `null` when they
  /// were written by another engine, for another source, or are damaged.
  /// [rebuild] compiles [source] the way the snapshot was, for the functions
  /// it left pending.
  static ({FunctionTemplate template, ModuleUnit? module})? decode(
    Uint8List bytes,
    String source,
    FunctionTemplate Function() rebuild,
  ) {
    if (bytes.length < _headerBytes) return null;
    // Code arrays and strings are viewed in place before they are copied,
    // which needs them aligned.
    final aligned = switch (bytes.offsetInBytes % 4) {
      0 => bytes,
      _ => Uint8List.fromList(bytes),
    };
    final reader = SnapshotReader(aligned, 0, source, SourceRebuild(rebuild));
    final isOurs =
        reader.u32() == _magic &&
        reader.u32() == format &&
        reader.u32() == source.length &&
        reader.u32() == sourceCheck(source);
    if (!isOurs) return null;
    try {
      final count = reader.u32();
      final tableBytes = reader.u32();
      reader.strings(count);
      if (reader.position != _headerBytes + tableBytes) return null;
      final module = reader.unit();
      reader.shapes();
      final template = reader.template(const []);
      if (reader.position != aligned.length) return null;
      return (template: template, module: module);
    } on Object {
      return null;
    }
  }

  /// A second hash of [source], independent of the one in its cache key, so
  /// a snapshot is never used for a source whose key merely collides.
  static int sourceCheck(String source) {
    var hash = 0x811c9dc5;
    for (var index = source.length - 1; index >= 0; index--) {
      hash = ((hash ^ source.codeUnitAt(index)) * 0x9e3779b1) & 0xffffffff;
    }
    return hash;
  }

  static const String _probe = r'''
    'use strict';
    var a = 1, b = 2.5, c = 'text', d = 10n, e = /x+y/gi, f = null;
    let { g, h: [i, ...j] = [], ...k } = { g: a, l: b };
    const m = (n, o = 2, ...p) => n + o * p.length ** 2;
    function* q(r) { yield* r; return typeof r; }
    async function s(t) { for await (const u of t) await u; }
    class V extends Object {
      static #w = 1; x = 2; #y() { return this.x; }
      get z() { return super.toString(); } set z(v) { this.x = v; }
      static { V.w = V.#w; }
    }
    label: for (const aa in { a }) { for (const ab of [aa]) { if (ab) continue label; break; } }
    switch (a) { case 1: a++; break; default: a--; }
    try { throw new Error(`t${a}u${b}`); } catch ({ message }) { c ??= message; } finally { a?.b?.(c); }
    var ac = String.raw`x${a}`, ad = [a, ...k ?? []], ae = { [c]: d, ad, af() {} };
    a += b; a -= b; a *= 2; a /= 2; a %= 3; a <<= 1; a >>= 1; a >>>= 1; a &= 7; a |= 1; a ^= 2;
    a &&= b; a ||= c; delete ae[c]; void (c in ae); a instanceof Object;
    while (a > 0) { a--; } do { a++; } while (a < 3);
    function ag() { return arguments.length; }
  ''';

  static int _fingerprint() {
    final program = Parser(_probe).parseProgram();
    final template = Compiler(_probe).compileProgram(program);
    var hash = 0xcbf29ce484222325 ^ _layout;
    void mix(int value) => hash = (hash ^ value) * 0x100000001b3;
    void walk(FunctionTemplate node) {
      mix(node.paramCount);
      mix(node.localCount);
      node.code.forEach(mix);
      node.captures.forEach(mix);
      for (final constant in node.constants) {
        constant.toString().codeUnits.forEach(mix);
      }
      mix(node.functions.length);
      node.functions.forEach(walk);
    }

    walk(template);
    mix(switch (Endian.host == Endian.little) {
      true => 1,
      false => 0,
    });
    return (hash ^ (hash >>> 32)) & 0x7fffffff;
  }
}
