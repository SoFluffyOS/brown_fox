import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_images.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_svg/engine.dart';

/// What lays out the widgets standing in for elements: the render object
/// that holds them.
abstract interface class SlotLayouter {
  /// The size of the slot of [node] for layout to place, or `null` when
  /// [node] has none.
  ReplacedBox? measureSlot(int node);

  /// Whether [node] is a block slot, which fills the width of its line.
  bool isBlockSlot(int node);

  /// The height of the slot of [node] laid out [width] wide.
  double? slotHeightAt(int node, double width);

  /// The baseline of the inline slot of [node], below its top.
  double? slotBaseline(int node);
}

/// Sizes the elements a host draws widgets for as replaced boxes, and every
/// other element as [ReplacedSizes] does, with the pictures of [images].
final class SlotSizes extends ReplacedSizes {
  SlotSizes({this.images});

  /// The pictures of the page, or `null` when its host shows none.
  final DocumentImages? images;

  /// The document sized, set as it is made.
  FluffyDocument? document;

  /// The addresses layout sized a box other than an `<img>` by.
  final Set<String> _layoutUrls = {};

  /// The render object laying the widgets out, once there is one.
  SlotLayouter? layouter;

  @override
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    if (layouter?.measureSlot(node) case final box?) return box;
    return super.measure(arena, node, style);
  }

  @override
  bool fillsContainer(DocumentArena arena, int node) =>
      (layouter?.isBlockSlot(node) ?? false) ||
      _hasRatioAlone(arena, node) ||
      super.fillsContainer(arena, node);

  /// Whether [node] shows an SVG with a viewBox but no size of its own,
  /// which takes the width there is, as in Chrome.
  bool _hasRatioAlone(DocumentArena arena, int node) {
    if (images == null || arena.tagAtom[node] != Atoms.img) return false;
    final vector = svgImage(node);
    return vector != null && vector.hasViewBox && !vector.sizesItself;
  }

  @override
  double? heightAt(DocumentArena arena, int node, double width) {
    // In lines that run down, the width of a picture is its height.
    if (document?.layout.standsUpright(node) ?? false) return null;
    return layouter?.slotHeightAt(node, width);
  }

  @override
  double? baselineOf(DocumentArena arena, int node) =>
      layouter?.slotBaseline(node);

  /// The address of the picture the `<img>` [node] shows and the density it
  /// is drawn at, picked from its `src`, `srcset` and `<picture>`.
  ({String url, double density})? _pickOf(int node) {
    final document = this.document;
    if (images == null || document == null) return null;
    final pick = PictureSource.imageOf(
      document.arena,
      node,
      document.styles.environment,
      deviceScale: document.layout.deviceScale,
    );
    if (pick == null || pick.url.trim().isEmpty) return null;
    return pick;
  }

  @override
  ui.Size? imageSize(int node) {
    final images = this.images;
    final pick = _pickOf(node);
    if (images == null || pick == null) return null;
    final size = switch (images.vectorOf(pick.url)) {
      final vector? => ui.Size(vector.width, vector.height),
      null => images.sizeOf(pick.url),
    };
    if (size == null || pick.density <= 0) return size;
    return size / pick.density;
  }

  @override
  ui.Image? image(int node) => switch (_pickOf(node)) {
    final pick? => images?.bitmapOf(pick.url),
    null => null,
  };

  @override
  SvgImage? svgImage(int node) => switch (_pickOf(node)) {
    final pick? => images?.vectorOf(pick.url),
    null => null,
  };

  @override
  ui.Image? imageForUrl(String url) => images?.bitmapOf(url);

  @override
  SvgImage? svgForUrl(String url) => images?.vectorOf(url);

  @override
  ui.Size? naturalSizeForUrl(String url) => images?.sizeOf(url);

  @override
  void layoutUsesUrl(String url) => _layoutUrls.add(url);

  /// A picture that could not be had, or one that names none and has alt
  /// text, which Chrome shows as that text too.
  @override
  bool isBroken(int node) {
    final images = this.images;
    final document = this.document;
    if (images == null || document == null) return false;
    if (_pickOf(node) case final pick?) return images.hasFailed(pick.url);
    final alt = document.arena.attribute(
      node,
      document.arena.atoms.intern('alt'),
    );
    return alt != null && alt.trim().isNotEmpty;
  }

  /// Marks what the picture at [url], which arrived or failed, may change
  /// the size of.
  void arrived(String url) {
    final document = this.document;
    if (document == null) return;
    final arena = document.arena;
    if (_layoutUrls.remove(url)) {
      final root = document.layout.rootElement();
      if (root != DocumentArena.noNode) {
        arena.markDirty(root, DirtyFlags.style | DirtyFlags.layout);
      }
    }
    for (final node in arena.descendants(0)) {
      final shows =
          arena.isElement(node) &&
          arena.tagAtom[node] == Atoms.img &&
          _pickOf(node)?.url == url;
      if (shows) arena.markDirty(node, DirtyFlags.layout | DirtyFlags.paint);
    }
  }
}
