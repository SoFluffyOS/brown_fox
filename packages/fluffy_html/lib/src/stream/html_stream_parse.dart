import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/parser.dart';
import 'package:fluffy_html/src/stream/html_chunk_decoder.dart';
import 'package:fluffy_html/src/stream/parsed_chunk.dart';

/// Parses a page as its bytes arrive, into an arena of its own, and hands
/// out what each piece added as a [ParsedChunk]. Runs on the parse worker;
/// a [StreamedHtml] puts the chunks together where the page is shown.
final class HtmlStreamParse {
  HtmlStreamParse(this._decoder) : _atomBase = AtomTable.shared.length {
    _atoms = AtomTable.fromShared();
    _arena = DocumentArena(_atoms, capacity: 4096);
    _parser = HtmlParser(_arena)..begin(_source);
  }

  final HtmlChunkDecoder _decoder;
  final int _atomBase;
  late final AtomTable _atoms;
  late final DocumentArena _arena;
  late final HtmlParser _parser;
  final GrowableSourceText _source = GrowableSourceText(64 * 1024);

  var _sentNodes = 0;
  var _sentAttrs = 0;
  var _sentClasses = 0;
  var _sentText = 0;
  late var _sentAtoms = _atomBase;
  var _wasOpen = Int32List(0);
  var _done = false;

  /// Parses [bytes]; returns what they added, or `null` when they ended
  /// inside a tag or a script and added no node yet.
  ParsedChunk? add(Uint8List bytes) {
    if (_done) return null;
    _source.append(_decoder.add(bytes));
    _parser.feed();
    if (_arena.length == _sentNodes) return null;
    return _take();
  }

  /// Parses the rest once every byte is in and returns the last chunk.
  ParsedChunk close() {
    _source.append(_decoder.close());
    _parser.finish();
    _done = true;
    return _take();
  }

  ParsedChunk _take() {
    final openNow = switch (_done) {
      true => Int32List(0),
      false => Int32List.fromList(_parser.openElements),
    };
    final nodes = ArenaChunk.take(
      _arena,
      fromNode: _sentNodes,
      fromAttr: _sentAttrs,
      fromClass: _sentClasses,
      wasOpen: _wasOpen,
      openNow: openNow,
    );
    final text = _source.slice(_sentText, _source.length);
    final newAtoms = _atoms.namesFrom(_sentAtoms);
    final chunk = ParsedChunk(
      nodes: nodes,
      text: text,
      atomBase: _atomBase,
      firstNewAtom: _sentAtoms,
      newAtoms: newAtoms,
      resources: scanResources(_arena, _sentNodes, _arena.length),
      inBody: _parser.inBody,
      quirksMode: switch (_parser.quirksKnown) {
        true => _parser.result.quirksMode,
        false => null,
      },
      done: _done,
      hasDeclarativeShadow: _done && _hasDeclarativeShadow(),
    );
    _sentNodes = _arena.length;
    _sentAttrs = _arena.attrCount;
    _sentClasses = _arena.classPoolLength;
    _sentText = _source.length;
    _sentAtoms += newAtoms.length;
    _wasOpen = openNow;
    return chunk;
  }

  bool _hasDeclarativeShadow() {
    final mode = _atoms.lookup('shadowrootmode');
    if (mode < 0) return false;
    for (var node = 0; node < _arena.length; node++) {
      if (_arena.tagAtom[node] == Atoms.template &&
          _arena.hasAttribute(node, mode)) {
        return true;
      }
    }
    return false;
  }
}
