import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/engine/edit_requests.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/pdf_engine_core.dart';
import 'package:fluffy_pdf/src/engine/raster_sink.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/raster/tracked_sink.dart';
import 'package:fluffy_pdf/src/syntax/file_source.dart';
import 'package:fluffy_pdf/src/syntax/partial_source.dart';
import 'package:fluffy_pdf/src/syntax/ranges.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';

/// What can be asked of an engine.
sealed class EngineCall {
  const EngineCall();
}

final class OpenCall extends EngineCall {
  const OpenCall(this.request);

  final OpenRequest request;
}

/// Says that a part of a download is there.
final class PartCall extends EngineCall {
  const PartCall(this.part, this.start, this.end);

  final int part;
  final int start;
  final int end;
}

/// Says that a download is not needed any more.
final class DropCall extends EngineCall {
  const DropCall(this.part);

  final int part;
}

final class CloseCall extends EngineCall {
  const CloseCall(this.handle);

  final int handle;
}

final class AddFontCall extends EngineCall {
  const AddFontCall(this.font, this.bytes);

  final StandardFont font;
  final Uint8List bytes;
}

final class AddMapsCall extends EngineCall {
  const AddMapsCall(this.collection, this.bytes);

  final CharacterCollection collection;
  final Uint8List bytes;
}

final class SizesCall extends EngineCall {
  const SizesCall(this.handle, this.from, this.to);

  final int handle;
  final int from;
  final int to;
}

final class PageCall extends EngineCall {
  const PageCall(this.handle, this.page, this.scale, {this.paper});

  final int handle;
  final int page;
  final double scale;

  /// The color to draw heavy pages on. Without it, all pages come as
  /// operations.
  final int? paper;
}

/// Asks for the image of a part of a page that the engine draws itself.
final class RasterCall extends EngineCall {
  const RasterCall(
    this.handle,
    this.page,
    this.scale, {
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.paper,
  });

  final int handle;
  final int page;
  final double scale;
  final int left;
  final int top;
  final int width;
  final int height;
  final int paper;
}

final class SpritesCall extends EngineCall {
  const SpritesCall(this.handle, this.page, this.scale);

  final int handle;
  final int page;
  final double scale;
}

final class ImageCall extends EngineCall {
  const ImageCall(
    this.handle,
    this.page,
    this.image,
    this.scale, {
    this.pattern = -1,
  });

  final int handle;
  final int page;
  final int image;
  final double scale;
  final int pattern;
}

/// Asks for a part of a photo, in pixels at [eighths] of its size.
final class PhotoCall extends EngineCall {
  const PhotoCall(
    this.handle,
    this.page,
    this.image,
    this.eighths, {
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.pattern = -1,
  });

  final int handle;
  final int page;
  final int image;
  final int pattern;
  final int eighths;
  final int left;
  final int top;
  final int width;
  final int height;
}

/// Says that nobody waits for the image with the ticket [id] any more.
final class GiveUpCall extends EngineCall {
  const GiveUpCall(this.id);

  final int id;
}

final class TextCall extends EngineCall {
  const TextCall(this.handle, this.page);

  final int handle;
  final int page;
}

final class SearchCall extends EngineCall {
  const SearchCall(
    this.handle,
    this.query, {
    required this.from,
    required this.to,
    required this.matchesCase,
    required this.isWholeWord,
  });

  final int handle;
  final String query;

  /// The first page to look at, and the one to stop before.
  final int from;
  final int to;
  final bool matchesCase;
  final bool isWholeWord;
}

final class LinksCall extends EngineCall {
  const LinksCall(this.handle, this.page);

  final int handle;
  final int page;
}

final class OutlineCall extends EngineCall {
  const OutlineCall(this.handle);

  final int handle;
}

/// Asks to read or change the fields and annotations of a document.
final class EditCall extends EngineCall {
  const EditCall(this.handle, this.request);

  final int handle;
  final EditRequest request;
}

/// Holds the open documents and answers calls. It runs in a worker isolate,
/// or in the page itself on the web.
final class EngineHost {
  EngineHost([RasterSink? rasters])
    : _rasters = switch (rasters) {
        null => null,
        _ => TrackedSink(rasters),
      };

  final TrackedSink? _rasters;
  final Map<int, Ranges> _parts = {};
  final Map<int, PartialSource> _partials = {};
  final StandardFonts _fonts = StandardFonts();
  final Map<int, EngineDocument> _documents = {};
  int _nextHandle = 1;

  Object? answer(EngineCall call) {
    final started = _rasters?.started;
    started?.clear();
    try {
      return _answer(call);
    } on MissingBytes catch (missing) {
      return MissingPart(
        missing.part,
        missing.start,
        missing.end,
        [...?started],
      );
    }
  }

  Object? _answer(EngineCall call) {
    switch (call) {
      case PartCall(:final part, :final start, :final end):
        (_parts[part] ??= Ranges()).add(start, end);
        _partials[part]?.forget();
        return null;
      case DropCall(:final part):
        _parts.remove(part);
        _partials.remove(part)?.close();
        return null;
      case OpenCall(:final request):
        return _open(request);
      case CloseCall(:final handle):
        _documents.remove(handle)?.close();
        return null;
      case AddFontCall(:final font, :final bytes):
        _fonts.add(font, bytes);
        return null;
      case AddMapsCall(:final collection, :final bytes):
        _fonts.maps.add(collection, bytes);
        return null;
      case SizesCall(:final from, :final to):
        return _document(call.handle).sizes(from, to);
      case PageCall(:final page, :final scale, :final paper):
        return _document(call.handle).page(page, scale, paper: paper);
      case RasterCall():
        return _document(call.handle).raster(call);
      case PhotoCall():
        return _document(call.handle).photo(call);
      case GiveUpCall(:final id):
        _rasters?.giveUp(id);
        return null;
      case SpritesCall(:final page, :final scale):
        return _document(call.handle).sprites(page, scale);
      case ImageCall(:final page, :final image, :final scale, :final pattern):
        return _document(
          call.handle,
        ).image(page, image, scale, pattern: pattern);
      case TextCall(:final page):
        return _document(call.handle).text(page);
      case SearchCall():
        return _document(call.handle).search(call);
      case LinksCall(:final page):
        return _document(call.handle).navigation.links(page);
      case OutlineCall():
        return _document(call.handle).navigation.outline();
      case EditCall(:final request):
        return _document(call.handle).editor.answer(request);
    }
  }

  EngineDocument _document(int handle) {
    final document = _documents[handle];
    if (document == null) throw StateError('The document was closed.');
    return document;
  }

  /// The sizes of the first pages, up to [count]. Of a download, only those
  /// that are there: the others are not worth a request each.
  static Float32List _firstSizes(EngineDocument document, int count, int part) {
    if (part == 0) return document.sizes(0, count);
    var sizes = document.sizes(0, 1);
    try {
      for (var known = 2; known <= count; known++) {
        sizes = document.sizes(0, known);
      }
    } on MissingBytes {
      // They follow with the pages.
    }
    return sizes;
  }

  /// Puts what is still being downloaded behind a check.
  PdfSource _guarded(int part, PdfSource file) {
    if (part == 0) return file;
    return _partials[part] = PartialSource(
      part,
      file,
      _parts[part] ??= Ranges(),
    );
  }

  OpenedDocument _open(OpenRequest request) {
    final part = request.part;
    final PdfSource source;
    if (_partials[part] case final known?) {
      source = known;
    } else if (request.bytes case final bytes?) {
      source = _guarded(part, MemorySource(bytes));
    } else {
      try {
        source = _guarded(part, openFileSource(request.path ?? ''));
      } on Exception catch (error) {
        throw PdfException(PdfError.file, 'The file cannot be read: $error');
      }
    }
    final EngineDocument document;
    try {
      document = EngineDocument(
        source,
        _fonts,
        utf8.encode(request.password),
        rasters: _rasters,
      );
      if (document.pages.length == 0) {
        throw const PdfException(
          PdfError.invalid,
          'The document has no pages.',
        );
      }
    } on Object {
      // A download is dropped by whoever started it.
      if (part == 0) source.close();
      rethrow;
    }
    final handle = _nextHandle++;
    _documents[handle] = document;
    final count = document.pages.length;
    Object? first;
    if (request.viewWidth > 0) {
      final index = request.firstPage.clamp(0, count - 1);
      final width = document.pages[index]?.width ?? 612;
      first = document.page(
        index,
        request.viewWidth / width,
        paper: request.paper,
      );
    }
    return (
      handle: handle,
      pageCount: count,
      first: first,
      // The rest follows once the first page is on the screen.
      firstSizes: _firstSizes(document, count.clamp(0, 8), part),
    );
  }
}
