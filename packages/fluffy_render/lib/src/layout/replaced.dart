import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// The content size of a replaced element.
typedef ReplacedBox = ({double width, double height});

/// Supplies natural sizes for elements whose content is not in the tree, such
/// as decoded images. The default knows only what attributes say.
class ReplacedSizes {
  const ReplacedSizes();

  /// Natural size of the image behind [node], once loaded.
  ui.Size? imageSize(int node) => null;

  /// The decoded image behind [node], once loaded, for painting.
  ui.Image? image(int node) => null;

  /// The decoded image at a CSS `url()`, once loaded, for backgrounds.
  ui.Image? imageForUrl(String url) => null;

  /// The content size of [node] if it is a replaced or form-control element,
  /// otherwise `null`.
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    final tag = arena.tagAtom[node];
    final attributeWidth = _pixels(arena, node, Atoms.width);
    final attributeHeight = _pixels(arena, node, Atoms.height);
    switch (tag) {
      case Atoms.img:
        return _image(node, attributeWidth, attributeHeight);
      case Atoms.input:
        return _input(arena, node, style, attributeWidth, attributeHeight);
      case Atoms.textarea:
        return _textarea(arena, node, style);
      case Atoms.select:
        final fontSize = style.fontSize;
        return (width: fontSize * 8, height: fontSize * 1.2);
    }
    final name = arena.atoms.resolve(tag);
    switch (name) {
      case 'canvas' || 'video' || 'iframe' || 'audio' || 'svg' || 'embed':
        return (width: attributeWidth ?? 300, height: attributeHeight ?? 150);
    }
    return null;
  }

  ReplacedBox _image(
    int node,
    double? attributeWidth,
    double? attributeHeight,
  ) {
    final natural = imageSize(node);
    final naturalWidth = natural?.width;
    final naturalHeight = natural?.height;
    switch ((attributeWidth, attributeHeight)) {
      case (final width?, final height?):
        return (width: width, height: height);
      case (final width?, null):
        final ratio = switch ((naturalWidth, naturalHeight)) {
          (final nw?, final nh?) when nw > 0 => nh / nw,
          _ => 1.0,
        };
        return (width: width, height: width * ratio);
      case (null, final height?):
        final ratio = switch ((naturalWidth, naturalHeight)) {
          (final nw?, final nh?) when nh > 0 => nw / nh,
          _ => 1.0,
        };
        return (width: height * ratio, height: height);
    }
    return (width: naturalWidth ?? 0, height: naturalHeight ?? 0);
  }

  ReplacedBox? _input(
    DocumentArena arena,
    int node,
    ComputedStyle style,
    double? attributeWidth,
    double? attributeHeight,
  ) {
    final type = (arena.attribute(node, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    final fontSize = style.fontSize;
    switch (type) {
      case 'hidden':
        return (width: 0, height: 0);
      case 'checkbox' || 'radio':
        return (width: 13, height: 13);
      case 'submit' || 'button' || 'reset':
        final label =
            arena.attribute(node, Atoms.valueAttr) ??
            switch (type) {
              'submit' => 'Submit',
              'reset' => 'Reset',
              _ => '',
            };
        return (width: label.length * fontSize * 0.55, height: fontSize * 1.15);
      case 'range':
        return (width: 129, height: 16);
      case 'color':
        return (width: 50, height: 27);
      case 'image':
        return _image(node, attributeWidth, attributeHeight);
    }
    final size =
        int.tryParse(arena.attribute(node, arena.atoms.intern('size')) ?? '') ??
        20;
    return (
      width: attributeWidth ?? size * fontSize * 0.574,
      height: fontSize * 1.15,
    );
  }

  ReplacedBox _textarea(DocumentArena arena, int node, ComputedStyle style) {
    final cols =
        int.tryParse(arena.attribute(node, arena.atoms.intern('cols')) ?? '') ??
        20;
    final rows =
        int.tryParse(arena.attribute(node, arena.atoms.intern('rows')) ?? '') ??
        2;
    final fontSize = style.fontSize;
    return (width: cols * fontSize * 0.55, height: rows * fontSize * 1.15);
  }

  static double? _pixels(DocumentArena arena, int node, int attribute) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return null;
    final digits = RegExp(r'^\s*(\d+(?:\.\d+)?)').firstMatch(raw);
    if (digits == null || raw.trim().endsWith('%')) return null;
    return double.tryParse(digits.group(1) ?? '');
  }
}
