import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/media.dart';

/// The image an `<img>` shows, chosen as Chrome chooses it: from the first
/// `<source>` of the `<picture>` around it whose `media` matches and whose
/// `type` it draws, else from its own `srcset` and `src`; within a
/// `srcset`, the candidate whose density suits the screen best.
abstract final class PictureSource {
  /// The `<source>` of the `<picture>` around the image [node] it takes its
  /// image from in [environment], or [DocumentArena.noNode] when it takes
  /// its own.
  static int selectedSource(
    DocumentArena arena,
    int node,
    MediaEnvironment environment,
  ) {
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode) return DocumentArena.noNode;
    final atoms = arena.atoms;
    if (arena.tagAtom[parent] != atoms.intern('picture')) {
      return DocumentArena.noNode;
    }
    final sourceTag = atoms.intern('source');
    final srcset = atoms.intern('srcset');
    final media = atoms.intern('media');
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode && child != node) {
      final candidate = child;
      child = arena.nextSiblingIdx[child];
      if (arena.tagAtom[candidate] != sourceTag) continue;
      final set = arena.attribute(candidate, srcset);
      if (set == null || set.trim().isEmpty) continue;
      final query = arena.attribute(candidate, media)?.trim() ?? '';
      if (query.isNotEmpty && !_matches(query, environment)) continue;
      final type = arena.attribute(candidate, Atoms.typeAttr)?.trim() ?? '';
      if (type.isNotEmpty && !_drawn(type)) continue;
      // A srcset with no candidate that parses offers nothing.
      if (_parse(set, environment.width).isEmpty) continue;
      return candidate;
    }
    return DocumentArena.noNode;
  }

  /// The element whose `width` and `height` attributes size the image
  /// [node]: the `<source>` it takes its image from when that has either,
  /// as Chrome maps a source's dimensions onto its image, else [node].
  static int sizedBy(
    DocumentArena arena,
    int node,
    MediaEnvironment environment,
  ) {
    final source = selectedSource(arena, node, environment);
    if (source == DocumentArena.noNode) return node;
    final dimensioned =
        arena.attribute(source, Atoms.width) != null ||
        arena.attribute(source, Atoms.height) != null;
    return switch (dimensioned) {
      true => source,
      false => node,
    };
  }

  /// The address of the image [node] shows in [environment] on a screen of
  /// [deviceScale] pixels to the CSS pixel, and the density it is drawn at:
  /// how many of its pixels make one CSS pixel. `null` when it names none.
  static ({String url, double density})? imageOf(
    DocumentArena arena,
    int node,
    MediaEnvironment environment, {
    double deviceScale = 1,
  }) {
    final atoms = arena.atoms;
    final source = selectedSource(arena, node, environment);
    final from = switch (source) {
      DocumentArena.noNode => node,
      _ => source,
    };
    final srcset = arena.attribute(from, atoms.intern('srcset'));
    final src = switch (source) {
      DocumentArena.noNode => arena.attribute(node, Atoms.srcAttr)?.trim(),
      _ => null,
    };
    final candidates = <_Candidate>[];
    if (srcset != null && srcset.trim().isNotEmpty) {
      final sizes = arena.attribute(from, atoms.intern('sizes'));
      final width = _sizesWidth(sizes, environment);
      candidates.addAll(_parse(srcset, width));
    }
    final hasOneX = candidates.any((candidate) => candidate.density == 1);
    if (src != null && src.isNotEmpty && !hasOneX) {
      candidates.add(_Candidate(src, 1));
    }
    if (candidates.isEmpty) return null;
    final chosen = _choose(candidates, deviceScale);
    return (url: chosen.url, density: chosen.density);
  }

  /// Whether the image [node] names an image anywhere: a `src`, a `srcset`
  /// or a `<source>` with one in the `<picture>` around it, whatever the
  /// media.
  static bool namesImage(DocumentArena arena, int node) {
    final atoms = arena.atoms;
    final src = arena.attribute(node, Atoms.srcAttr) ?? '';
    if (src.trim().isNotEmpty) return true;
    final srcset = atoms.intern('srcset');
    if ((arena.attribute(node, srcset) ?? '').trim().isNotEmpty) return true;
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode) return false;
    if (arena.tagAtom[parent] != atoms.intern('picture')) return false;
    final sourceTag = atoms.intern('source');
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode && child != node) {
      final names =
          arena.tagAtom[child] == sourceTag &&
          (arena.attribute(child, srcset) ?? '').trim().isNotEmpty;
      if (names) return true;
      child = arena.nextSiblingIdx[child];
    }
    return false;
  }

  static final Map<String, MediaCondition> _conditions = {};

  static bool _matches(String query, MediaEnvironment environment) {
    final condition = _conditions[query] ??= MediaCondition.parse(query);
    if (_conditions.length > 512) _conditions.clear();
    return condition.matches(environment);
  }

  /// The image types Chrome draws.
  static bool _drawn(String type) {
    final base = type.split(';').first.trim().toLowerCase();
    return switch (base) {
      'image/png' ||
      'image/jpeg' ||
      'image/jpg' ||
      'image/pjpeg' ||
      'image/gif' ||
      'image/webp' ||
      'image/avif' ||
      'image/svg+xml' ||
      'image/bmp' ||
      'image/x-icon' ||
      'image/vnd.microsoft.icon' ||
      'image/apng' => true,
      _ => false,
    };
  }

  /// The width `sizes` gives the image in [environment]: the first length
  /// whose condition matches, the viewport's width when none does.
  static double _sizesWidth(String? sizes, MediaEnvironment environment) {
    final viewport = environment.width;
    if (sizes == null || sizes.trim().isEmpty) return viewport;
    for (final entry in _splitTopLevel(sizes)) {
      final text = entry.trim();
      if (text.isEmpty) continue;
      // The length is the last token; a condition before it is in brackets
      // or names a media type.
      final cut = _lengthStart(text);
      final condition = text.substring(0, cut).trim();
      final length = text.substring(cut).trim();
      if (condition.isNotEmpty && !_matches(condition, environment)) continue;
      return _length(length, viewport) ?? viewport;
    }
    return viewport;
  }

  /// Where the length of a `sizes` entry starts: a `calc()` that ends it,
  /// or its last word.
  static int _lengthStart(String entry) {
    if (entry.endsWith(')')) {
      final call = entry.lastIndexOf('calc(');
      return switch (call >= 0) {
        true => call,
        false => entry.length,
      };
    }
    final space = entry.lastIndexOf(RegExp(r'\s'));
    return space + 1;
  }

  static double? _length(String text, double viewport) {
    final lower = text.toLowerCase();
    if (lower.startsWith('calc(') && lower.endsWith(')')) {
      return _calc(lower.substring(5, lower.length - 1), viewport);
    }
    final match = RegExp(r'^(-?[\d.]+)(px|vw|em|rem)?$').firstMatch(lower);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    return switch (match.group(2)) {
      'vw' => value * viewport / 100,
      'em' || 'rem' => value * 16,
      'px' => value,
      _ => switch (value == 0) {
        true => 0,
        false => null,
      },
    };
  }

  /// A sum or difference of lengths, as `sizes` writes one in `calc()`.
  static double? _calc(String text, double viewport) {
    final terms = RegExp(
      r'([+-]?)\s*([\d.]+(?:px|vw|em|rem))',
    ).allMatches(text);
    var total = 0.0;
    var any = false;
    for (final term in terms) {
      final value = _length(term.group(2) ?? '', viewport);
      if (value == null) return null;
      total += switch (term.group(1)) {
        '-' => -value,
        _ => value,
      };
      any = true;
    }
    return switch (any) {
      true => total,
      false => null,
    };
  }

  static List<String> _splitTopLevel(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x28) depth++;
      if (unit == 0x29 && depth > 0) depth--;
      if (unit == 0x2C && depth == 0) {
        parts.add(text.substring(start, index));
        start = index + 1;
      }
    }
    parts.add(text.substring(start));
    return parts;
  }

  /// The candidates of a `srcset`, each with its density against an image
  /// [width] CSS pixels wide.
  static List<_Candidate> _parse(String srcset, double width) {
    final out = <_Candidate>[];
    var index = 0;
    final length = srcset.length;
    bool isSpace(int unit) =>
        unit == 0x20 ||
        unit == 0x09 ||
        unit == 0x0A ||
        unit == 0x0C ||
        unit == 0x0D;
    while (index < length) {
      while (index < length &&
          (isSpace(srcset.codeUnitAt(index)) ||
              srcset.codeUnitAt(index) == 0x2C)) {
        index++;
      }
      if (index >= length) break;
      final urlStart = index;
      while (index < length && !isSpace(srcset.codeUnitAt(index))) {
        index++;
      }
      var url = srcset.substring(urlStart, index);
      var descriptors = '';
      if (url.endsWith(',')) {
        url = url.replaceFirst(RegExp(r',+$'), '');
      } else {
        final descriptorStart = index;
        var depth = 0;
        while (index < length) {
          final unit = srcset.codeUnitAt(index);
          if (unit == 0x28) depth++;
          if (unit == 0x29 && depth > 0) depth--;
          if (unit == 0x2C && depth == 0) break;
          index++;
        }
        descriptors = srcset.substring(descriptorStart, index).trim();
      }
      if (url.isEmpty) continue;
      var density = 1.0;
      var valid = true;
      for (final descriptor in descriptors.split(RegExp(r'\s+'))) {
        if (descriptor.isEmpty) continue;
        final value = double.tryParse(
          descriptor.substring(0, descriptor.length - 1),
        );
        final unit = descriptor[descriptor.length - 1].toLowerCase();
        if (value == null || value <= 0) {
          valid = false;
          continue;
        }
        switch (unit) {
          case 'x':
            density = value;
          case 'w':
            density = switch (width > 0) {
              true => value / width,
              false => 1,
            };
          case 'h':
            break;
          default:
            valid = false;
        }
      }
      if (valid) out.add(_Candidate(url, density));
    }
    return out;
  }

  /// The candidate Chrome picks for [deviceScale]: the densest needed,
  /// taking the one below when the screen stands nearer to it.
  static _Candidate _choose(List<_Candidate> candidates, double deviceScale) {
    final sorted = [...candidates]
      ..sort((a, b) => a.density.compareTo(b.density));
    var index = 0;
    for (; index < sorted.length - 1; index++) {
      final next = sorted[index + 1].density;
      if (next < deviceScale) continue;
      final current = sorted[index].density;
      final mean = math.sqrt(current * next);
      final takesNext =
          (deviceScale <= 1 && deviceScale > current) || deviceScale >= mean;
      if (takesNext) return sorted[index + 1];
      break;
    }
    return sorted[index];
  }
}

final class _Candidate {
  const _Candidate(this.url, this.density);

  final String url;
  final double density;
}
