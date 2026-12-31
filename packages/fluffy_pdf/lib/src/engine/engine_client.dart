import 'dart:async';

import 'package:fluffy_pdf/src/download/document_download.dart';
import 'package:fluffy_pdf/src/engine/edit_requests.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/engine/engine_worker.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_inbox.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Talks to the engine from the main isolate.
///
/// There is one engine for the app. It stays once started, so only the first
/// document pays for starting it.
final class EngineClient {
  EngineClient._();

  static final EngineClient instance = EngineClient._();

  final EngineWorker _worker = EngineWorker();
  final Map<CharacterCollection, Future<void>> _maps = {};
  final Map<StandardFont, Future<void>> _fonts = {};

  final Map<int, DocumentDownload> _downloads = {};
  int _nextPart = 1;

  /// Has [call] answered, as often as it takes until all it needs is there, or
  /// null once it is not wanted any more.
  Future<Object?> _call(EngineCall call, {bool Function()? isWanted}) async {
    while (true) {
      final answer = await _worker.call(call, isWanted: isWanted);
      if (answer is! MissingPart) return answer;
      answer.started.forEach(discard);
      final download = _downloads[answer.part];
      if (download == null) throw const DownloadStopped();
      await download.need(
        answer.start,
        answer.end,
        isUrgent: _isUrgent(call),
      );
    }
  }

  /// Whether [call] is worth fetching parts out of turn. The others look at
  /// so much of a document that they wait for all of it.
  static bool _isUrgent(EngineCall call) => switch (call) {
    SizesCall(:final from, :final to) => to - from == 1,
    SearchCall() || OutlineCall() => false,
    EditCall(request: ReadFields()) => false,
    _ => true,
  };

  /// Lets the engine read a file that [download] has not finished. Returns the
  /// number for [OpenRequest].
  int follow(DocumentDownload download) {
    final part = _nextPart++;
    _downloads[part] = download;
    download.listen(
      (start, end) => unawaited(_worker.call(PartCall(part, start, end))),
    );
    return part;
  }

  Future<void> unfollow(int part) async {
    _downloads.remove(part);
    await _worker.call(DropCall(part));
  }

  Future<T> _ask<T>(EngineCall call) async {
    final answer = await _call(call);
    if (answer is T) return answer;
    throw StateError('Unexpected answer to $call.');
  }

  /// Starts the engine if it is not running yet.
  Future<void> start() => _call(const CloseCall(0));

  Future<OpenedDocument> open(OpenRequest request) => _ask(OpenCall(request));

  /// Loads the fonts that a page was found to need.
  Future<void> addFonts(MissingFonts missing) => Future.wait([
    ...missing.fonts.map(_load),
    for (final collection in missing.collections)
      _maps[collection] ??= _readMaps(collection),
  ]);

  Future<void> close(int handle) => _call(CloseCall(handle));

  Future<Float32List> sizes(int handle, int from, int to) =>
      _ask(SizesCall(handle, from, to));

  /// The page at [page].
  Future<PageContent> page(int handle, int page, double scale) async {
    final content = await _page(PageCall(handle, page, scale));
    return content ?? (throw StateError('Page $page did not come.'));
  }

  /// The page at [page] for a view, where a heavy one may come as an image on
  /// [paper]. Null if [isWanted] says that the view moved on before it was
  /// read.
  Future<PageContent?> pageInView(
    int handle,
    int page,
    double scale, {
    required int paper,
    required bool Function() isWanted,
  }) => _page(PageCall(handle, page, scale, paper: paper), isWanted: isWanted);

  Future<PageContent?> _page(
    PageCall call, {
    bool Function()? isWanted,
  }) async {
    // A replacement font can turn out to lack nothing else, so this ends.
    for (var attempt = 0; attempt < 8; attempt++) {
      final answer = await _call(call, isWanted: isWanted);
      if (answer is MissingFonts) {
        await addFonts(answer);
        continue;
      }
      if (answer is PageContent?) return answer;
    }
    throw StateError('The fonts of page ${call.page} could not be loaded.');
  }

  /// Has a part of a page drawn.
  Future<RasterTicket?> raster(RasterCall call) => _ask(call);

  /// Has a part of a photo decoded.
  Future<RasterTicket?> photo(PhotoCall call) => _ask(call);

  /// Gives the RGBA pixels of [ticket] to [use] once they are all there. It may
  /// only look at them until it returns. Every ticket has to be used once, or
  /// discarded.
  Future<T> pixels<T>(
    RasterTicket ticket,
    FutureOr<T> Function(Uint8List pixels) use,
  ) => _worker.rasters.pixels(ticket, use);

  /// Gives every strip of [ticket] to [reader] as it comes, instead of
  /// [pixels].
  Future<void> strips(RasterTicket ticket, StripReader reader) =>
      _worker.rasters.strips(ticket, reader);

  /// How many images are on their way.
  @visibleForTesting
  int get awaitedImages => _worker.rasters.length;

  /// Leaves out what is not drawn of [ticket] yet. Whoever waits for it gets it
  /// as it is then, and is not to show it.
  void giveUp(RasterTicket ticket) =>
      unawaited(_worker.call(GiveUpCall(ticket.id)));

  /// Drops the pixels of [ticket] as they come.
  void discard(RasterTicket ticket) {
    giveUp(ticket);
    unawaited(strips(ticket, (_, _) {}));
  }

  /// Drops all that is on its way for [content].
  void discardPage(PageContent content) {
    final raster = content.raster;
    if (raster != null) discard(raster);
    content.ready.values.forEach(discardImage);
  }

  void discardImage(ImageData image) {
    final photo = image.photo;
    if (photo != null) discard(photo.ticket);
  }

  Future<GlyphSprites?> sprites(int handle, int page, double scale) =>
      _ask(SpritesCall(handle, page, scale));

  Future<ImageData?> image(
    int handle,
    int page,
    int image,
    double scale, {
    int pattern = -1,
  }) => _ask(ImageCall(handle, page, image, scale, pattern: pattern));

  Future<PageText> text(int handle, int page) async {
    final answer = await _call(TextCall(handle, page));
    if (answer is! MissingFonts) return answer as PageText;
    await addFonts(answer);
    return _ask(TextCall(handle, page));
  }

  /// Looks for text on some of the pages of [call].
  Future<FoundText> search(SearchCall call) async {
    // Each language that a document uses may have to be loaded.
    for (var attempt = 0; attempt < 8; attempt++) {
      final answer = await _call(call);
      if (answer is! MissingFonts) return answer as FoundText;
      await addFonts(answer);
    }
    return (matches: const <PdfMatch>[], next: call.to);
  }

  Future<List<PageLink>> links(int handle, int page) =>
      _ask(LinksCall(handle, page));

  /// Reads or changes fields and annotations.
  Future<T> edit<T>(int handle, EditRequest request) =>
      _ask(EditCall(handle, request));

  Future<List<OutlineNode>> outline(int handle) => _ask(OutlineCall(handle));

  Future<void> _readMaps(CharacterCollection collection) async {
    final data = await rootBundle.load(
      'packages/fluffy_pdf/assets/cmaps/${collection.ordering}.bin',
    );
    await _call(
      AddMapsCall(collection, Uint8List.sublistView(data)),
    );
  }

  Future<void> _load(StandardFont font) => _fonts[font] ??= _read(font);

  Future<void> _read(StandardFont font) async {
    final style = switch ((font.isBold, font.isItalic)) {
      (false, false) => '',
      (true, false) => 'Bold',
      (false, true) => 'Italic',
      (true, true) => 'BoldItalic',
    };
    final name = switch (font.family) {
      StandardFamily.sans => 'FoxitSans$style',
      StandardFamily.serif => 'FoxitSerif$style',
      StandardFamily.mono => 'FoxitFixed$style',
      StandardFamily.symbol => 'FoxitSymbol',
      StandardFamily.dingbats => 'FoxitDingbats',
    };
    final data = await rootBundle.load(
      'packages/fluffy_pdf/assets/fonts/$name.cff',
    );
    final bytes = Uint8List.sublistView(data);
    await _call(AddFontCall(font, bytes));
  }
}
