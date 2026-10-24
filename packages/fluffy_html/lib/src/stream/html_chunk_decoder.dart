import 'dart:convert';
import 'dart:typed_data';

/// Turns the bytes of a page into text as they arrive, keeping a character
/// split between two chunks for the next one.
abstract interface class HtmlChunkDecoder {
  /// The text [bytes] complete.
  String add(Uint8List bytes);

  /// What is left once every byte is in.
  String close();
}

/// Makes a decoder for one page, on the worker that parses it. It must be a
/// top-level or static function, or a closure over sendable values only.
typedef HtmlChunkDecoderFactory = HtmlChunkDecoder Function();

/// UTF-8 with malformed sequences replaced and a leading byte order mark
/// dropped.
final class Utf8ChunkDecoder implements HtmlChunkDecoder {
  Utf8ChunkDecoder() {
    _sink = const Utf8Decoder(
      allowMalformed: true,
    ).startChunkedConversion(StringConversionSink.fromStringSink(_out));
  }

  final StringBuffer _out = StringBuffer();
  late final ByteConversionSink _sink;
  var _started = false;

  @override
  String add(Uint8List bytes) {
    var body = bytes;
    if (!_started && body.isNotEmpty) {
      _started = true;
      final hasMark =
          body.length >= 3 &&
          body[0] == 0xEF &&
          body[1] == 0xBB &&
          body[2] == 0xBF;
      if (hasMark) body = Uint8List.sublistView(body, 3);
    }
    _sink.add(body);
    return _take();
  }

  @override
  String close() {
    _sink.close();
    return _take();
  }

  String _take() {
    final text = _out.toString();
    _out.clear();
    return text;
  }
}
