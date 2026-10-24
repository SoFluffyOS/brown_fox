import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';

/// A piece of a page parsed while it downloads: the text that arrived, the
/// nodes parsed from it and the files they name. Sent from the parse worker
/// to the isolate that shows the page.
final class ParsedChunk {
  const ParsedChunk({
    required this.nodes,
    required this.text,
    required this.atomBase,
    required this.firstNewAtom,
    required this.newAtoms,
    required this.resources,
    required this.inBody,
    required this.quirksMode,
    required this.done,
    this.hasDeclarativeShadow = false,
  });

  final ArenaChunk nodes;

  /// The decoded text since the last chunk; the spans index into the text
  /// of every chunk so far, joined.
  final String text;

  /// The length of the shared atom table the parse started from.
  final int atomBase;

  /// The atom id of the first of [newAtoms].
  final int firstNewAtom;

  /// Names the parse interned since the last chunk, in id order.
  final List<String> newAtoms;

  /// Files the new nodes name, in document order.
  final List<ScannedResource> resources;

  /// Whether the parse reached the body, so the head is complete.
  final bool inBody;

  /// Whether the page lays out in quirks mode, or `null` while that is not
  /// known yet.
  final bool? quirksMode;

  /// Whether this is the last chunk: the whole page is parsed.
  final bool done;

  /// Whether the page holds a `<template shadowrootmode>`; set on the last
  /// chunk.
  final bool hasDeclarativeShadow;
}
