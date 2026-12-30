import 'dart:math';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/content/interpreter.dart';
import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/engine/annotations.dart';
import 'package:fluffy_pdf/src/engine/document_editor.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/engine/field_font.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/navigation.dart';
import 'package:fluffy_pdf/src/engine/photo_places.dart';
import 'package:fluffy_pdf/src/engine/raster_sink.dart';
import 'package:fluffy_pdf/src/engine/text_extractor.dart';
import 'package:fluffy_pdf/src/filters/scratch.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/fonts/cff.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/fonts/pdf_font.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/image/image_decoder.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/page_rasterizer.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';
import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:fluffy_pdf/src/text/text_search.dart';

/// The fonts that stand in for ones a file does not embed, shared by all the
/// documents of an engine.
final class StandardFonts {
  final Map<StandardFont, FontProgram> _programs = {};

  /// The character maps of Chinese, Japanese and Korean fonts.
  final CharacterMaps maps = CharacterMaps();

  /// Adds the font file [bytes] for [font].
  void add(StandardFont font, Uint8List bytes) {
    final program = CffFont.parse(bytes);
    if (program != null) _programs[font] = program;
  }

  FontProgram? operator [](StandardFont font) => _programs[font];
}

/// One open document.
final class EngineDocument implements FontProvider {
  EngineDocument(
    PdfSource source,
    this.standard,
    List<int> password, {
    this.rasters,
  }) : file = openPdfFile(source, password: password) {
    pages = PageTree(file);
  }

  final StandardFonts standard;

  /// Draws heavy pages, where that is possible.
  final RasterSink? rasters;
  final PdfFile file;
  late final PageTree pages;
  late final Navigation navigation = Navigation(file, pages);

  final Map<Object, PdfFont> _fonts = {};
  final List<OutlineCache?> _outlines = [];
  final Map<int, DisplayList> _lists = {};
  final Set<StandardFont> _missing = {};
  final Set<CharacterCollection> _missingMaps = {};

  bool get _isIncomplete => _missing.isNotEmpty || _missingMaps.isNotEmpty;
  late final Set<int> _hiddenGroups = _readHiddenGroups();

  /// The photos that were looked at last.
  final Map<PdfStream, JpegIndex> _photos = {};

  /// How much older lists and photos may take, besides the latest one.
  static const int _maxListBytes = 2000000;
  static const int _maxPhotoBytes = 4000000;

  /// Smaller photos are left to the platform's decoder.
  static const int _minPhotoPixels = 1000000;

  /// The most pixels of a photo that are kept as a whole. When that is not
  /// sharp enough, the part in view is decoded larger.
  static const int _maxWholePhoto = 3000000;
  static const int _largeContents = 200000;

  /// Width and height of each page from [from] up to [to].
  Float32List sizes(int from, int to) {
    final sizes = Float32List((to - from) * 2);
    for (var i = from; i < to; i++) {
      final page = pages[i];
      sizes[(i - from) * 2] = page?.width ?? 612;
      sizes[(i - from) * 2 + 1] = page?.height ?? 792;
    }
    return sizes;
  }

  @override
  PdfFont? font(Object? reference) {
    final known = _fonts[reference ?? _unnamed];
    if (known != null) return known;
    // Text in a font that is not there is still worth showing.
    final dict = switch (file.resolve(reference)) {
      final PdfDict dict => dict,
      _ => _unnamed,
    };
    final id = _outlines.length;
    final font = PdfFont(id, dict, (like) {
      final program = standard[like];
      if (program == null) _missing.add(like);
      return program;
    }, _mapsOf);
    final program = font.program;
    _outlines.add(switch (program) {
      null => null,
      final found => OutlineCache(found),
    });
    return _fonts[reference ?? _unnamed] = font;
  }

  late final PdfDict _unnamed = PdfDict({
    'Subtype': const PdfName('Type1'),
    'BaseFont': const PdfName('Helvetica'),
    'Encoding': const PdfName('WinAnsiEncoding'),
  }, file);

  CharacterMaps? _mapsOf(CharacterCollection collection) {
    if (standard.maps.has(collection)) return standard.maps;
    _missingMaps.add(collection);
    return null;
  }

  static final PathBuffer _nothing = PathBuffer();

  @override
  PathBuffer outline(PdfFont font, int glyph) => _outline(font.id, glyph);

  PathBuffer _outline(int font, int glyph) =>
      _outlines[font]?[glyph] ?? _nothing;

  Set<int> _readHiddenGroups() {
    final settings = file.catalog.dict('OCProperties')?.dict('D');
    if (settings == null) return const {};
    final hidden = <int>{};
    if (settings.name('BaseState') == 'OFF') {
      final all = file.catalog.dict('OCProperties')?['OCGs'];
      if (all is List<Object?>) {
        hidden.addAll(all.whereType<PdfRef>().map((ref) => ref.number));
      }
      if (settings['ON'] case final List<Object?> shown) {
        hidden.removeAll(shown.whereType<PdfRef>().map((ref) => ref.number));
      }
    }
    if (settings['OFF'] case final List<Object?> off) {
      hidden.addAll(off.whereType<PdfRef>().map((ref) => ref.number));
    }
    final groups = file.catalog.dict('OCProperties')?['OCGs'];
    if (groups is! List<Object?>) return hidden;
    // Some are only meant for paper. Firefox and Chrome hide them too.
    for (final ref in groups.whereType<PdfRef>()) {
      final group = file.resolve(ref);
      if (group is! PdfDict) continue;
      final view = group.dict('Usage')?.dict('View');
      if (view?.name('ViewState') == 'OFF') hidden.add(ref.number);
    }
    return hidden;
  }

  /// Works out the visibility expression [value]: a group, or `/And`, `/Or`
  /// or `/Not` with more expressions.
  bool _isShown(Object? value, int depth) {
    if (value is PdfRef && _hiddenGroups.contains(value.number)) return false;
    final list = file.resolve(value);
    if (list is! List<Object?> || list.isEmpty || depth > 32) return true;
    final parts = [
      for (final part in list.skip(1)) _isShown(part, depth + 1),
    ];
    return switch (list.first) {
      PdfName(value: 'Or') => parts.contains(true),
      PdfName(value: 'Not') => !parts.contains(true),
      _ => !parts.contains(false),
    };
  }

  bool _isHidden(Object? group) {
    if (_hiddenGroups.isEmpty) return false;
    if (group is PdfRef && _hiddenGroups.contains(group.number)) return true;
    final dict = file.resolve(group);
    if (dict is! PdfDict || dict.name('Type') != 'OCMD') return false;
    if (dict.raw('VE') case final expression?) {
      return !_isShown(expression, 0);
    }
    final members = switch (dict.raw('OCGs')) {
      final PdfRef ref => switch (file.resolve(ref)) {
        final List<Object?> list => list,
        _ => [ref],
      },
      final List<Object?> list => list,
      _ => const <Object?>[],
    };
    if (members.isEmpty) return false;
    final states = [
      for (final member in members)
        member is PdfRef && _hiddenGroups.contains(member.number),
    ];
    return switch (dict.name('P')) {
      'AllOn' => states.contains(true),
      'AnyOff' => !states.contains(true),
      'AllOff' => states.contains(false),
      _ => !states.contains(false),
    };
  }

  final Scratch<Uint8List> _contentMemory = Scratch();

  /// What draws [page]. It is only good until the next call.
  Uint8List _contents(PdfPageNode page) {
    final contents = page.dict['Contents'];
    if (contents is PdfStream) {
      return decodeStream(contents, memory: _contentMemory).bytes;
    }
    if (contents is! List<Object?>) return Uint8List(0);
    final parts = BytesBuilder(copy: false);
    for (final item in contents) {
      final part = file.resolve(item);
      if (part is! PdfStream) continue;
      parts
        ..add(decodeStream(part).bytes)
        ..addByte(10);
    }
    return parts.takeBytes();
  }

  final Scratch<DisplayListBuilder> _recorder = Scratch();

  DisplayList _list(int index, PdfPageNode page) {
    final known = _lists.remove(index);
    if (known != null) return _lists[index] = known;
    final interpreter = ContentInterpreter(
      fonts: this,
      resolver: file,
      isHidden: _isHidden,
      out: (_recorder.take() ?? DisplayListBuilder())..clear(),
    );
    final matrix = page.matrix;
    interpreter
      ..setBaseMatrix(matrix)
      // A page of a few points is only ever seen enlarged.
      ..coarseFrom = min(2, page.width / 300);
    final contents = _contents(page);
    // This much is likely to become a heavy page, so its helpers can start.
    if (contents.length > _largeContents) rasters?.start();
    // Clips of the content are not for the annotations.
    interpreter.out.save();
    interpreter.run(contents, page.resources);
    interpreter.out.restore();
    final overlay = ContentInterpreter(
      fonts: this,
      resolver: file,
      isHidden: _isHidden,
      out: interpreter.out,
    )..setBaseMatrix(matrix);
    drawAnnotations(
      page.dict,
      overlay,
      matrix,
      fonts: _fieldFont,
      form: file.catalog.dict('AcroForm'),
      readText: _textOf,
    );
    final list = interpreter.out.build();
    _recorder.put(interpreter.out);
    if (_isIncomplete) return list;
    _lists[index] = list;
    _trim(_lists, (list) => list.size, _maxListBytes);
    return list;
  }

  /// Drops the oldest entries until all but the latest fit in [limit].
  static void _trim<K, V>(Map<K, V> cache, int Function(V) size, int limit) {
    var total = -size(cache.values.last);
    for (final value in cache.values) {
      total += size(value);
    }
    while (total > limit && cache.length > 1) {
      final oldest = cache.remove(cache.keys.first);
      if (oldest != null) total -= size(oldest);
    }
  }

  GlyphSprites _sprites(DisplayList list, double scale) => GlyphAtlas(
    (key) => _outline(key >> 16, key & 0xFFFF),
  ).build(list, scale);

  PageOps _ops(DisplayList list, double scale) => PageOps(
    ops: list.ops,
    numbers: list.numbers,
    verbs: list.verbs,
    points: list.points,
    glyphColors: list.glyphColors,
    shadings: list.shadings,
    patterns: [
      for (final pattern in list.patterns)
        PatternOps(
          cell: _ops(pattern.cell, scale),
          sprites: _sprites(pattern.cell, scale),
          left: pattern.left,
          top: pattern.top,
          right: pattern.right,
          bottom: pattern.bottom,
          stepX: pattern.stepX,
          stepY: pattern.stepY,
          images: _slots(pattern.cell),
        ),
    ],
    texts: list.texts,
  );

  static List<ImageSlot> _slots(DisplayList list) => [
    for (final image in list.images)
      (
        id: image.stream.id,
        pixelsPerPoint: 1 / image.extent,
        place: image.place,
      ),
  ];

  /// The page at [index] for a view of [scale] pixels to the point. Returns
  /// [MissingFonts] if fonts have to be added first.
  ///
  /// With [paper], a heavy page comes as an image on that color, if the
  /// engine can draw all of it.
  Object page(int index, double scale, {int? paper}) {
    final page = pages[index];
    if (page == null) {
      return (
        width: 612.0,
        height: 792.0,
        scale: scale,
        ops: _ops(DisplayListBuilder().build(), scale),
        sprites: _sprites(DisplayListBuilder().build(), scale),
        images: const <ImageSlot>[],
        ready: const <int, ImageData>{},
        isHeavy: false,
        isDrawnByEngine: false,
        raster: null,
        photos: const <PhotoPlace>[],
      );
    }
    final list = _list(index, page);
    if (_isIncomplete) {
      return _takeMissing();
    }
    final isHeavy = list.verbs.length > _maxVerbs;
    if (isHeavy && paper != null) {
      final rasters = this.rasters;
      if (rasters != null && canRasterize(list.ops)) {
        final width = max(1, (page.width * scale).round());
        final height = max(1, (page.height * scale).round());
        RasterTicket? ticket;
        if (isSmallRaster(width.toDouble(), height.toDouble())) {
          ticket = rasters.ticket(
            scale: scale,
            left: 0,
            top: 0,
            width: width,
            height: height,
          );
          rasters.draw(
            _ops(list, scale),
            _sprites(list, scale),
            ticket,
            paper,
          );
        }
        final nothing = DisplayListBuilder().build();
        return (
          width: page.width,
          height: page.height,
          scale: scale,
          ops: _ops(nothing, scale),
          sprites: _sprites(nothing, scale),
          images: const <ImageSlot>[],
          ready: const <int, ImageData>{},
          isHeavy: true,
          isDrawnByEngine: true,
          raster: ticket,
          // The engine only draws pages without images.
          photos: const <PhotoPlace>[],
        );
      }
    }
    // A JPEG only has to be copied, so it comes along with the page.
    final ready = <int, ImageData>{};
    for (final (i, image) in list.images.indexed) {
      if (ready.length >= 4 || !_isJpeg(image.stream.dict)) continue;
      final data = _load(image, scale);
      if (data != null) ready[i] = data;
    }
    return (
      width: page.width,
      height: page.height,
      scale: scale,
      ops: _ops(list, scale),
      sprites: _sprites(list, scale),
      images: _slots(list),
      ready: ready,
      isHeavy: isHeavy,
      isDrawnByEngine: false,
      raster: null,
      photos: photoPlaces(list, page.width, page.height),
    );
  }

  /// Pages with more path segments than this are kept as an image, since the
  /// GPU would take too long to draw them again for every frame.
  static const int _maxVerbs = 6000;

  /// Draws a part of a page.
  RasterTicket? raster(RasterCall call) {
    final page = pages[call.page];
    final rasters = this.rasters;
    if (page == null || rasters == null) return null;
    final list = _list(call.page, page);
    final ticket = rasters.ticket(
      scale: call.scale,
      left: call.left,
      top: call.top,
      width: call.width,
      height: call.height,
    );
    rasters.draw(
      _ops(list, ticket.scale),
      _sprites(list, ticket.scale),
      ticket,
      call.paper,
    );
    return ticket;
  }

  /// Decodes a part of a photo.
  RasterTicket? photo(PhotoCall call) {
    final rasters = this.rasters;
    final use = _use(call.page, call.image, call.pattern);
    if (rasters == null || use == null) return null;
    final data = _decode(use, 1, keepsProfile: true);
    if (data == null) return null;
    final photo = _photo(use, data);
    if (photo == null) return null;
    final ticket = rasters.ticket(
      scale: call.eighths / 8,
      left: call.left,
      top: call.top,
      width: call.width,
      height: call.height,
    );
    rasters.decode(photo, ticket, call.eighths, data.profile);
    return ticket;
  }

  /// The index of [data], the image of [use], if it is a large photo whose
  /// parts can be decoded on their own.
  JpegIndex? _photo(ImageUse use, ImageData data) {
    if (!data.isEncoded || data.mask != null || rasters == null) return null;
    if (data.width * data.height < _minPhotoPixels) return null;
    final known = _photos.remove(use.stream);
    if (known != null) return _photos[use.stream] = known;
    final photo = JpegIndex.read(data.bytes);
    if (photo == null) return null;
    _photos[use.stream] = photo;
    _trim(_photos, (photo) => photo.size, _maxPhotoBytes);
    return photo;
  }

  /// The pixels of [use], or the file for the platform, or a large photo that
  /// is on its way.
  ImageData? _load(ImageUse use, double scale) {
    final rasters = this.rasters;
    if (rasters == null) return _decode(use, scale);
    final data = _decode(use, scale, keepsProfile: true);
    if (data == null) return null;
    final photo = _photo(use, data);
    if (photo == null) {
      if (data.profile == null) return data;
      return _decode(use, scale);
    }
    var eighths = fittingEighths(
      data.width,
      data.height,
      eighthsFor(data.width, use.extent * data.width * scale),
    );
    int width() => photoSize(data.width, eighths);
    int height() => photoSize(data.height, eighths);
    while (eighths > 1 && width() * height() > _maxWholePhoto) {
      eighths--;
    }
    final ticket = rasters.ticket(
      scale: eighths / 8,
      left: 0,
      top: 0,
      width: width(),
      height: height(),
    );
    rasters.decode(photo, ticket, eighths, data.profile);
    return ImageData(
      bytes: Uint8List(0),
      width: data.width,
      height: data.height,
      isEncoded: false,
      photo: (ticket: ticket, eighths: eighths),
    );
  }

  /// The fonts that were asked for in vain. Whatever used them is read again
  /// the next time.
  MissingFonts _takeMissing() {
    final missing = _missing.toList();
    final maps = _missingMaps.toList();
    _missing.clear();
    _missingMaps.clear();
    _fonts.removeWhere(
      (_, font) =>
          font.isWaiting ||
          font.program == null && missing.contains(font.replaced),
    );
    return MissingFonts(missing, maps);
  }

  static bool _isJpeg(PdfDict dict) {
    if (dict.has('SMask') || dict.has('Mask')) return false;
    final space = dict['ColorSpace'];
    final isSimple = switch (space) {
      PdfName(value: 'DeviceGray' || 'DeviceRGB') => true,
      _ => false,
    };
    final isJpeg = switch (dict['Filter']) {
      PdfName(value: 'DCTDecode') => true,
      [PdfName(value: 'DCTDecode')] => true,
      _ => false,
    };
    return isSimple && isJpeg;
  }

  static ImageData? _decode(
    ImageUse image,
    double scale, {
    bool keepsProfile = false,
  }) {
    try {
      return decodeImage(image, scale, keepsProfile: keepsProfile);
    } on RangeError {
      return null;
    }
  }

  /// The glyphs of the page at [index] at another [scale].
  GlyphSprites? sprites(int index, double scale) {
    final page = pages[index];
    if (page == null) return null;
    return _sprites(_list(index, page), scale);
  }

  /// The image [image] of the page at [index]. With [pattern], it is one of
  /// the images of that pattern of the page.
  ImageData? image(int index, int image, double scale, {int pattern = -1}) {
    final use = _use(index, image, pattern);
    if (use == null) return null;
    return _load(use, scale);
  }

  ImageUse? _use(int index, int image, int pattern) {
    final page = pages[index];
    if (page == null) return null;
    var list = _list(index, page);
    if (pattern >= 0) {
      if (pattern >= list.patterns.length) return null;
      list = list.patterns[pattern].cell;
    }
    if (image >= list.images.length) return null;
    return list.images[image];
  }

  /// The letters in [form], which is drawn in [rect].
  String _textOf(PdfStream form, List<double> rect) {
    final letters = StringBuffer();
    ContentInterpreter(
      fonts: this,
      resolver: file,
      isHidden: _isHidden,
      onText: (text, _, _, _, _, _, _) => letters.write(text),
    ).annotation(form, rect);
    return letters.toString();
  }

  /// The text of the page at [index], or [MissingFonts].
  Object text(int index) {
    final extractor = TextExtractor();
    final page = pages[index];
    if (page == null) return extractor.finish();
    ContentInterpreter(
        fonts: this,
        resolver: file,
        isHidden: _isHidden,
        onText: extractor.add,
      )
      ..setBaseMatrix(page.matrix)
      ..run(_contents(page), page.resources);
    // Outlines do not matter here, only what the codes mean.
    final needsMaps = _missingMaps.isNotEmpty;
    final missing = _takeMissing();
    if (needsMaps) return missing;
    return extractor.finish();
  }

  /// Pages are drawn between two parts of a search, so none may take long.
  static const Duration _searchTime = Duration(milliseconds: 8);

  /// Looks for text until some time has passed. Returns [FoundText], or
  /// [MissingFonts].
  Object search(SearchCall call) {
    final time = Stopwatch()..start();
    final search = TextSearch(
      call.query,
      matchesCase: call.matchesCase,
      isWholeWord: call.isWholeWord,
    );
    final matches = <PdfMatch>[];
    var page = call.from;
    while (page < call.to && time.elapsed < _searchTime) {
      final answer = text(page);
      if (answer is! PageText) return answer;
      final places = search.matches(answer.text);
      for (var i = 0; i < places.length; i += 2) {
        matches.add((
          page: page,
          start: places[i],
          end: places[i + 1],
          boxes: answer.boxesOf(places[i], places[i + 1]),
        ));
      }
      page++;
    }
    return (matches: matches, next: page);
  }

  /// Reads and changes fields and annotations.
  late final DocumentEditor editor = DocumentEditor(
    file,
    pages,
    _fieldFont,
    onChanged: (changed) {
      for (final page in changed) {
        pages.forget(page);
        _lists.remove(page);
      }
    },
    openStates: (page) {
      final interpreter = ContentInterpreter(
        fonts: this,
        resolver: file,
        isHidden: _isHidden,
      )..run(_contents(page), page.resources);
      return interpreter.openStates;
    },
  );

  final Map<String, FieldFont> _fieldFonts = {};

  /// The font that forms of this document call [name], or one like it.
  FieldFont _fieldFont(String name) {
    if (_fieldFonts[name] case final known?) return known;
    final own = file.catalog
        .dict('AcroForm')
        ?.dict('DR')
        ?.dict('Font')
        ?.raw(name);
    final reference = switch (file.resolve(own)) {
      PdfDict() => own,
      _ => PdfDict({
        'Type': const PdfName('Font'),
        'Subtype': const PdfName('Type1'),
        'BaseFont': PdfName(standardFontName(standardFontFor(name, 0))),
        'Encoding': const PdfName('WinAnsiEncoding'),
      }, file),
    };
    final used = font(reference) ?? PdfFont(0, _unnamed, (_) => null, _mapsOf);
    final made = FieldFont(name, reference, used);
    // Its letters are only known once its file is there.
    if (used.program != null) _fieldFonts[name] = made;
    return made;
  }

  void close() => file.close();
}
