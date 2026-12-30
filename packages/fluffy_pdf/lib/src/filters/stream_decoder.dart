import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/inflate.dart';
import 'package:fluffy_pdf/src/filters/scratch.dart';
import 'package:fluffy_pdf/src/filters/simple_filters.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// The image format that is left when every general filter was undone.
typedef ImageFilter = ({String name, PdfDict? params});

/// The bytes of a stream, and the image filter they are still encoded with.
typedef DecodedStream = ({Uint8List bytes, ImageFilter? image});

/// Undoes the filters of [stream] up to the first image filter.
///
/// With [memory], the result may only be good until the next one that uses it.
DecodedStream decodeStream(
  PdfStream stream, {
  int sizeHint = 0,
  Scratch<Uint8List>? memory,
}) {
  final dict = stream.dict;
  final filters = _list(dict, 'Filter', 'F');
  final params = _list(dict, 'DecodeParms', 'DP');
  // The input of a second filter cannot be in the memory it writes to.
  final room = switch (filters.length) {
    1 => memory,
    _ => null,
  };
  var bytes = stream.rawBytes;
  for (var i = 0; i < filters.length; i++) {
    final filter = filters[i];
    if (filter is! PdfName) continue;
    final options = switch (i < params.length) {
      true => params[i],
      false => null,
    };
    final param = switch (options) {
      final PdfDict value => value,
      _ => null,
    };
    switch (filter.value) {
      case 'FlateDecode' || 'Fl':
        bytes = _unpredicted(
          inflate(bytes, sizeHint: sizeHint, memory: room),
          param,
        );
      case 'LZWDecode' || 'LZW':
        bytes = _unpredicted(
          decodeLzw(bytes, earlyChange: param?.integer('EarlyChange') ?? 1),
          param,
        );
      case 'ASCIIHexDecode' || 'AHx':
        bytes = decodeAsciiHex(bytes);
      case 'ASCII85Decode' || 'A85':
        bytes = decodeAscii85(bytes);
      case 'RunLengthDecode' || 'RL':
        bytes = decodeRunLength(bytes);
      case 'DCTDecode' || 'DCT':
        return (bytes: bytes, image: (name: 'DCTDecode', params: param));
      case 'CCITTFaxDecode' || 'CCF':
        return (bytes: bytes, image: (name: 'CCITTFaxDecode', params: param));
      case 'JBIG2Decode' || 'JPXDecode':
        return (bytes: bytes, image: (name: filter.value, params: param));
      // The file was decrypted when it was read.
      case 'Crypt':
        break;
      // What cannot be read is left out, not shown as noise.
      default:
        return (bytes: Uint8List(0), image: null);
    }
  }
  return (bytes: bytes, image: null);
}

List<Object?> _list(PdfDict dict, String key, String short) {
  final value = dict[key] ?? dict[short];
  if (value == null) return const [];
  if (value is! List<Object?>) return [value];
  return [for (final item in value) dict.resolver.resolve(item)];
}

Uint8List _unpredicted(Uint8List bytes, PdfDict? params) {
  if (params == null) return bytes;
  return undoPredictor(
    bytes,
    predictor: params.integer('Predictor') ?? 1,
    colors: params.integer('Colors') ?? 1,
    bits: params.integer('BitsPerComponent') ?? 8,
    columns: params.integer('Columns') ?? 1,
  );
}
