import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/api/text_pictures.dart';
import 'package:fluffy_pdf/src/download/document_download.dart';
import 'package:fluffy_pdf/src/download/platform.dart';
import 'package:fluffy_pdf/src/engine/edit_requests.dart';
import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/engine/field_appearance.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/render/dark_page.dart';
import 'package:fluffy_pdf/src/render/page_painter.dart';
import 'package:fluffy_pdf/src/render/page_picture.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the bytes of a document come from.
sealed class PdfSourceRef {
  const PdfSourceRef();

  /// The file at [path]. It is read piece by piece as pages are shown.
  const factory PdfSourceRef.file(String path) = PdfFileRef;

  /// A document in memory.
  const factory PdfSourceRef.bytes(Uint8List bytes) = PdfBytesRef;

  /// The file at [url], which is downloaded with [headers].
  ///
  /// It goes into a temporary file. With [keptAt], the path of a file, it is
  /// kept there and only downloaded if that is missing. On the web it goes into
  /// memory, and the browser decides what is kept.
  const factory PdfSourceRef.network(
    Uri url, {
    Map<String, String> headers,
    String? keptAt,
  }) = PdfNetworkRef;

  /// An asset of the app.
  const factory PdfSourceRef.asset(String name, {AssetBundle? bundle}) =
      PdfAssetRef;
}

/// A document in a file.
@immutable
final class PdfFileRef extends PdfSourceRef {
  const PdfFileRef(this.path);

  final String path;

  @override
  bool operator ==(Object other) => other is PdfFileRef && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// A document in memory.
@immutable
final class PdfBytesRef extends PdfSourceRef {
  const PdfBytesRef(this.bytes);

  final Uint8List bytes;

  @override
  bool operator ==(Object other) =>
      other is PdfBytesRef && identical(other.bytes, bytes);

  @override
  int get hashCode => identityHashCode(bytes);
}

/// A document to download.
@immutable
final class PdfNetworkRef extends PdfSourceRef {
  const PdfNetworkRef(this.url, {this.headers = const {}, this.keptAt});

  final Uri url;
  final Map<String, String> headers;
  final String? keptAt;

  @override
  bool operator ==(Object other) =>
      other is PdfNetworkRef &&
      other.url == url &&
      other.keptAt == keptAt &&
      mapEquals(other.headers, headers);

  @override
  int get hashCode => Object.hash(url, keptAt);
}

/// A document in the assets of the app.
@immutable
final class PdfAssetRef extends PdfSourceRef {
  const PdfAssetRef(this.name, {this.bundle});

  final String name;
  final AssetBundle? bundle;

  @override
  bool operator ==(Object other) =>
      other is PdfAssetRef && other.name == name && other.bundle == bundle;

  @override
  int get hashCode => Object.hash(name, bundle);
}

/// An open document.
///
/// Close it with [close] when it is no longer needed.
final class PdfDocument {
  PdfDocument._(this.opened, [this._download, this._part = 0]);

  /// Where it comes from, if that is the web.
  final DocumentDownload? _download;
  final int _part;

  /// Whether all of it is there. A large document from the web can be read
  /// while it is downloaded. Searches, the table of contents and forms then
  /// wait for the rest.
  bool get isComplete => _download?.isComplete ?? true;

  /// Opens [source]. Throws a `PdfException` if that fails. [onProgress] is
  /// told which share of a download has arrived, or null if the server doesn't
  /// say how much there is.
  static Future<PdfDocument> open(
    PdfSourceRef source, {
    String password = '',
    void Function(double? share)? onProgress,
  }) => openForView(
    source,
    password: password,
    onProgress: (share) {
      onProgress?.call(share);
      return true;
    },
  );

  /// Opens [source] and makes the page at [firstPage] ready for a view of
  /// [viewWidth] pixels on the way.
  @internal
  static Future<PdfDocument> openForView(
    PdfSourceRef source, {
    String password = '',
    int firstPage = 0,
    double viewWidth = 0,
    int paper = 0xFFFFFFFF,
    DownloadProgress? onProgress,
  }) async {
    DocumentDownload? download;
    String? path;
    Uint8List? bytes;
    switch (source) {
      case PdfFileRef():
        path = source.path;
      case PdfBytesRef():
        bytes = source.bytes;
      case PdfNetworkRef(:final keptAt?) when DownloadStore.isKept(keptAt):
        path = keptAt;
      case PdfNetworkRef(:final url, :final headers, :final keptAt):
        download = await DocumentDownload.start(
          url,
          headers: headers,
          keptAt: keptAt,
          onProgress: onProgress ?? (_) => true,
        );
        path = download.path;
        bytes = download.bytes;
      case PdfAssetRef(:final name, :final bundle):
        bytes = Uint8List.sublistView(await (bundle ?? rootBundle).load(name));
    }
    final part = switch (download) {
      DocumentDownload(isComplete: false) => EngineClient.instance.follow(
        download,
      ),
      _ => 0,
    };
    final OpenedDocument opened;
    try {
      opened = await EngineClient.instance.open((
        path: path,
        bytes: bytes,
        password: password,
        firstPage: firstPage,
        viewWidth: viewWidth,
        paper: paper,
        part: part,
      ));
    } on Object {
      if (part != 0) await EngineClient.instance.unfollow(part);
      await download?.stop();
      rethrow;
    }
    download?.opened();
    if (opened.first case final MissingFonts missing) {
      unawaited(EngineClient.instance.addFonts(missing));
    }
    return PdfDocument._(opened, download, part);
  }

  /// Starts the engine ahead of time, which saves the first document of an app
  /// a few milliseconds.
  static Future<void> warmUp() => EngineClient.instance.start();

  @internal
  final OpenedDocument opened;

  bool _isClosed = false;

  int get pageCount => opened.pageCount;

  /// The size of the page at [index] in points, of which 72 make an inch.
  Future<ui.Size> pageSize(int index) async {
    RangeError.checkValidIndex(index, this, 'index', pageCount);
    final sizes = await EngineClient.instance.sizes(
      opened.handle,
      index,
      index + 1,
    );
    return ui.Size(sizes[0], sizes[1]);
  }

  /// The text of the page at [index].
  Future<PageText> text(int index) {
    RangeError.checkValidIndex(index, this, 'index', pageCount);
    return EngineClient.instance.text(opened.handle, index);
  }

  /// Finds [query] on the pages from [from] up to [to], page by page. Case
  /// does not count unless [matchesCase] is set.
  Stream<PdfMatch> search(
    String query, {
    int from = 0,
    int? to,
    bool matchesCase = false,
    bool isWholeWord = false,
  }) => searchParts(
    query,
    from: from,
    to: to ?? pageCount,
    matchesCase: matchesCase,
    isWholeWord: isWholeWord,
  ).expand((matches) => matches);

  /// Like [search], with all the matches of a few pages at a time.
  @internal
  Stream<List<PdfMatch>> searchParts(
    String query, {
    required int from,
    required int to,
    required bool matchesCase,
    required bool isWholeWord,
  }) async* {
    final end = math.min(to, pageCount);
    for (var page = math.max(0, from); page < end && !_isClosed;) {
      final FoundText found;
      try {
        found = await EngineClient.instance.search(
          SearchCall(
            opened.handle,
            query,
            from: page,
            to: end,
            matchesCase: matchesCase,
            isWholeWord: isWholeWord,
          ),
        );
      } on DownloadStopped {
        return;
      }
      yield found.matches;
      page = found.next;
    }
  }

  /// The links on the page at [index].
  Future<List<PageLink>> links(int index) {
    RangeError.checkValidIndex(index, this, 'index', pageCount);
    return EngineClient.instance.links(opened.handle, index);
  }

  /// The table of contents, which is empty for many documents.
  Future<List<OutlineNode>> outline() =>
      EngineClient.instance.outline(opened.handle);

  /// Draws the page at [index] into an image [width] pixels wide, on
  /// [background]. With [isDark], it is light on dark, as in a dark `PdfView`:
  /// photos keep their colors, but not scans of a whole page.
  Future<ui.Image> render(
    int index, {
    required int width,
    ui.Color background = const ui.Color(0xFFFFFFFF),
    bool isDark = false,
  }) async {
    final engine = EngineClient.instance;
    final size = await pageSize(index);
    final scale = width / size.width;
    final page = await engine.page(opened.handle, index, scale);
    final glyphs = await GlyphImages.prepare(page.sprites, scale, page.ops);
    final images = <(int, int), DrawableImage>{};
    Future<void> load(int pattern, int image, double pixelsPerPoint) async {
      ImageData? data;
      if (pattern < 0) data = page.ready[image];
      data ??= await engine.image(
        opened.handle,
        index,
        image,
        scale,
        pattern: pattern,
      );
      if (data == null) return;
      final eighths = fittingEighths(
        data.width,
        data.height,
        eighthsFor(data.width, data.width * scale / pixelsPerPoint),
      );
      var drawable = await prepareImage(data, eighths);
      if (drawable == null) return;
      final photo = data.photo;
      if (photo != null && photo.eighths < eighths) {
        // In a view, only the part that shows is decoded at this size.
        final ticket = await engine.photo(
          PhotoCall(
            opened.handle,
            index,
            image,
            eighths,
            left: 0,
            top: 0,
            width: photoSize(data.width, eighths),
            height: photoSize(data.height, eighths),
            pattern: pattern,
          ),
        );
        if (ticket != null) {
          drawable.dispose();
          drawable = DrawableImage(await receive(ticket));
        }
      }
      images[(pattern, image)] = drawable;
    }

    await Future.wait([
      for (final (i, slot) in page.images.indexed)
        load(-1, i, slot.pixelsPerPoint),
      for (final (p, pattern) in page.ops.patterns.indexed)
        for (final (i, slot) in pattern.images.indexed)
          load(p, i, slot.pixelsPerPoint),
    ]);
    final picture = recordPage(
      page.ops,
      glyphs,
      (pattern, image) => images[(pattern, image)],
      size: size,
      scale: scale,
    );
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    final height = (size.height * scale).round();
    // Whole pixels, so the last row is covered too.
    final sheet = ui.Offset.zero & ui.Size(width / scale, height / scale);
    void paintPage() => canvas
      ..drawRect(sheet, ui.Paint()..color = background)
      ..drawPicture(picture);
    switch (isDark) {
      case true:
        paintDarkPage(canvas, sheet, page.photos, paintPage);
      case false:
        paintPage();
    }
    final scaled = recorder.endRecording();
    try {
      return await scaled.toImage(width, height);
    } finally {
      scaled.dispose();
      picture.dispose();
      glyphs.dispose();
      for (final image in images.values) {
        image.dispose();
      }
    }
  }

  // Changes.

  final _Changes _changes = _Changes();
  EditState? _state;

  /// Notifies its listeners after every change to a field or an annotation.
  Listenable get changes => _changes;

  /// Tells which pages look different after a change.
  @internal
  Stream<Set<int>> get changedPages => _changedPages.stream;
  final StreamController<Set<int>> _changedPages = StreamController.broadcast(
    sync: true,
  );

  bool get canUndo => _state?.canUndo ?? false;

  bool get canRedo => _state?.canRedo ?? false;

  /// Whether anything was changed since the document was opened or saved.
  bool get hasUnsavedChanges => _state?.hasUnsaved ?? false;

  Future<EditState> _edit(EditRequest request) async {
    final state = await EngineClient.instance.edit<EditState>(
      opened.handle,
      request,
    );
    _changed(state);
    return state;
  }

  void _changed(EditState state) {
    _state = state;
    if (_isClosed) return;
    _changedPages.add(state.pages);
    _changes.notify();
  }

  /// Takes the last change back.
  Future<void> undo() => _edit(const MoveInHistory(isRedo: false));

  /// Makes the change again that was taken back last.
  Future<void> redo() => _edit(const MoveInHistory(isRedo: true));

  /// The fields of the form, or those on [page] only.
  Future<List<PdfFormField>> fields({int? page}) =>
      EngineClient.instance.edit(opened.handle, ReadFields(page ?? -1));

  /// Fills [value] into the field called [name]: its text, or what is to be
  /// chosen. An empty one clears it, and turns a check box off.
  Future<void> setField(String name, String value) => fillForm({
    name: [if (value.isNotEmpty) value],
  });

  /// Fills in several fields as one change. The values are as in
  /// [PdfFormField.values].
  Future<void> fillForm(Map<String, List<String>> values) async {
    final engine = EngineClient.instance;
    final pictures = <TextPicture, PictureMask>{};
    while (true) {
      final answer = await engine.edit<Object>(
        opened.handle,
        FillFields(values, pictures),
      );
      if (answer is EditState) return _changed(answer);
      if (answer is! MissingPictures) return;
      for (final text in answer.texts) {
        pictures[text] = await drawText(text);
      }
    }
  }

  /// Gives the fields called [names], or all of them, the values they are to
  /// start with, which mostly is none.
  Future<void> clearForm([List<String>? names]) async => fillForm(
    await EngineClient.instance.edit(opened.handle, ReadDefaults(names)),
  );

  /// What is filled in, by the names of the fields.
  Future<Map<String, List<String>>> formData() async => {
    for (final field in await fields())
      if (field.kind != PdfFieldKind.button &&
          field.kind != PdfFieldKind.signature)
        field.name: field.values,
  };

  /// Draws a signature into the field called [name]. The points of [strokes]
  /// go from 0 to 1 across a box that is [aspect] times as wide as it is high.
  /// Without strokes, the field is cleared.
  ///
  /// This is ink on paper. It doesn't prove who signed.
  Future<void> signField(
    String name,
    List<List<ui.Offset>> strokes, {
    double aspect = 3,
  }) => _edit(
    SignField(
      name,
      [
        for (final stroke in strokes)
          [
            for (final point in stroke) ...[point.dx, point.dy],
          ],
      ],
      aspect,
    ),
  );

  /// The highlights, notes and other annotations on the page at [index], from
  /// the lowest to the topmost.
  Future<List<PdfAnnotation>> annotations(int index) {
    RangeError.checkValidIndex(index, this, 'index', pageCount);
    return EngineClient.instance.edit(opened.handle, ReadAnnotations(index));
  }

  /// Marks lines of the page at [page], or puts a note there. [boxes] are the
  /// left, top, right and bottom of each line in points. Of a note, only the
  /// top left corner matters.
  ///
  /// Draws on the page too: a rectangle or an ellipse into its box, and ink,
  /// lines and arrows along [strokes], which are x and y in turn. Returns null
  /// if there is nothing to draw.
  Future<PdfAnnotation?> addAnnotation(
    PdfAnnotationKind kind, {
    required int page,
    List<double> boxes = const [],
    List<List<double>> strokes = const [],
    ui.Color color = const ui.Color(0xFFFFD400),
    ui.Color? fillColor,
    double lineWidth = 2,
    double opacity = 1,
    String text = '',
    String author = '',
  }) async {
    RangeError.checkValidIndex(page, this, 'page', pageCount);
    final state = await _edit(
      AddAnnotation(
        PdfAnnotation(
          id: 0,
          page: page,
          kind: kind,
          boxes: boxes,
          strokes: strokes,
          lineWidth: lineWidth,
          fillColor: fillColor?.toARGB32(),
          color: color.toARGB32(),
          opacity: opacity,
          text: text,
          author: author,
        ),
      ),
    );
    return state.annotation;
  }

  /// Changes how [annotation] looks or what it says. Returns it as it is then,
  /// or null if it is gone.
  Future<PdfAnnotation?> updateAnnotation(
    PdfAnnotation annotation, {
    ui.Color? color,
    ui.Color? fillColor,
    double? opacity,
    double? lineWidth,
    List<double>? boxes,
    List<List<double>>? strokes,
    String? text,
    String? author,
  }) async {
    final state = await _edit(
      UpdateAnnotation(
        PdfAnnotation(
          id: annotation.id,
          page: annotation.page,
          kind: annotation.kind,
          boxes: boxes ?? annotation.boxes,
          strokes: strokes ?? annotation.strokes,
          lineWidth: lineWidth ?? annotation.lineWidth,
          fillColor: fillColor?.toARGB32() ?? annotation.fillColor,
          color: color?.toARGB32() ?? annotation.color,
          opacity: opacity ?? annotation.opacity,
          text: text ?? annotation.text,
          author: author ?? annotation.author,
        ),
      ),
    );
    return state.annotation;
  }

  /// Moves [annotation] by [distance] in points. Those of kinds that cannot be
  /// made here stay where they are.
  Future<PdfAnnotation?> moveAnnotation(
    PdfAnnotation annotation,
    ui.Offset distance,
  ) {
    final moved = annotation.movedBy(distance.dx, distance.dy);
    return updateAnnotation(
      annotation,
      boxes: moved.boxes,
      strokes: moved.strokes,
    );
  }

  Future<void> removeAnnotation(PdfAnnotation annotation) =>
      _edit(RemoveAnnotations(annotation.page, {annotation.id}));

  /// Removes all the annotations of the page at [index]. Links and form fields
  /// stay.
  Future<void> removeAnnotations(int index) async {
    final all = await annotations(index);
    if (all.isEmpty) return;
    await _edit(
      RemoveAnnotations(index, {for (final one in all) one.id}),
    );
  }

  /// The document as a file, with all changes. They are added at the end of
  /// the original, which keeps everything else in it as it was. A document
  /// with a password keeps it.
  ///
  /// With [isFlat], fields and annotations become part of the pages and can no
  /// longer be changed.
  Future<Uint8List> save({bool isFlat = false}) async {
    final bytes = await EngineClient.instance.edit<Uint8List>(
      opened.handle,
      SaveDocument(isFlat: isFlat),
    );
    final state = _state;
    if (state == null || isFlat || !state.hasUnsaved) return bytes;
    _state = (
      pages: const {},
      canUndo: state.canUndo,
      canRedo: state.canRedo,
      hasUnsaved: false,
      annotation: null,
    );
    _changes.notify();
    return bytes;
  }

  /// Frees what the document holds. Views of it must be gone by then.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _changes.dispose();
    unawaited(_changedPages.close());
    await EngineClient.instance.close(opened.handle);
    if (_part != 0) await EngineClient.instance.unfollow(_part);
    await _download?.stop();
  }
}

final class _Changes extends ChangeNotifier {
  void notify() => notifyListeners();
}
