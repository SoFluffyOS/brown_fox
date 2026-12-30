import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// An outline that something is cut to.
typedef ClipShape = ({Uint8List verbs, Float32List points, bool isEvenOdd});

/// Where a page shows a picture, in points.
final class PhotoPlace {
  const PhotoPlace(this.corners, this.clips);

  /// The four corners, one after the other around the picture.
  final Float32List corners;

  /// It only shows within all of these.
  final List<ClipShape> clips;
}

/// Pages with more pictures than this are most likely one picture in pieces.
const int _maxPhotos = 200;

/// The share of a page from which on pictures are the page itself, as when it
/// was scanned.
const double _maxShare = 0.6;

/// Finds the pictures on a page of [width] times [height] points that should
/// look the same on a dark page: photos, but not drawings of one color, those
/// that let the paper through, or a scan of the whole page.
List<PhotoPlace> photoPlaces(DisplayList list, double width, double height) {
  if (list.images.isEmpty) return const [];
  final ops = list.ops;
  final numbers = list.numbers;
  final photos = <PhotoPlace>[];
  final clips = <ClipShape>[];
  final areas = <double>[];
  // How many clips and photos there were, and whether what follows was
  // see-through, at each thing that a restore ends.
  final open = <(int, int, bool)>[];
  var isMixed = false;
  var number = 0;
  var verb = 0;
  var point = 0;
  var at = 0;

  ClipShape shape(int count, {required bool isEvenOdd}) {
    final from = point;
    final first = verb;
    for (final end = verb + count; verb < end; verb++) {
      point += switch (list.verbs[verb]) {
        PathVerb.move || PathVerb.line => 2,
        PathVerb.cubic => 6,
        _ => 0,
      };
    }
    return (
      verbs: Uint8List.sublistView(list.verbs, first, verb),
      points: Float32List.sublistView(list.points, from, point),
      isEvenOdd: isEvenOdd,
    );
  }

  while (at < ops.length) {
    switch (ops[at]) {
      case DrawOp.fill:
        shape(ops[at + 3], isEvenOdd: false);
        at += 4;
      case DrawOp.stroke:
        shape(ops[at + 3], isEvenOdd: false);
        number += 2;
        at += 4;
      case DrawOp.glyphs:
        at += 4;
      case DrawOp.save:
        open.add((clips.length, photos.length, isMixed));
        at++;
      case DrawOp.restore:
        if (open.isNotEmpty) {
          final (count, _, wasMixed) = open.removeLast();
          clips.length = count;
          isMixed = wasMixed;
        }
        at++;
      case DrawOp.clip:
        clips.add(shape(ops[at + 2], isEvenOdd: ops[at + 1] == 1));
        at += 3;
      case DrawOp.layer:
        open.add((clips.length, photos.length, isMixed));
        isMixed = isMixed || ops[at + 1] != 0 || ops[at + 2] != 255;
        at += 3;
      case DrawOp.maskLayer:
        // It cuts a shape out of all that its layer has so far.
        final (_, before, _) = open.lastOrNull ?? (0, 0, false);
        photos.length = before;
        areas.length = before;
        open.add((clips.length, photos.length, isMixed));
        isMixed = true;
        number += 2;
        at += 3;
      case DrawOp.transform:
        number += 6;
        at++;
      case DrawOp.image:
        final use = list.images[ops[at + 1]];
        final blend = ops[at + 3] & (DrawFlags.coarse - 1);
        final isPlain = ops[at + 2] >>> 24 & 255 == 255 && blend == 0;
        if (isPlain && !isMixed && _isPhoto(use.stream.dict)) {
          final corners = _corners(numbers, number);
          areas.add(_area(corners, clips, width, height));
          photos.add(
            PhotoPlace(corners, [
              for (final clip in clips)
                (
                  verbs: Uint8List.fromList(clip.verbs),
                  points: Float32List.fromList(clip.points),
                  isEvenOdd: clip.isEvenOdd,
                ),
            ]),
          );
          if (photos.length > _maxPhotos) return const [];
        }
        number += 6;
        at += 4;
      case DrawOp.shading || DrawOp.pattern:
        number += 6;
        at += 4;
      case DrawOp.text:
        number += switch (ops[at + 3] & TextStyles.stroked) {
          0 => 7,
          _ => 8,
        };
        at += 4;
      default:
        return const [];
    }
  }
  final covered = areas.fold(0.0, (sum, area) => sum + area);
  if (covered > width * height * _maxShare) return const [];
  return photos;
}

/// Whether the image of [dict] covers what is under it, and has more than two
/// colors.
bool _isPhoto(PdfDict dict) {
  if (dict.has('SMask') || dict.has('Mask')) return false;
  if (dict.boolean('ImageMask') ?? false) return false;
  if ((dict.integer('SMaskInData') ?? 0) != 0) return false;
  if (dict.integer('BitsPerComponent') == 1) return false;
  final filters = switch (dict['Filter']) {
    final List<Object?> several => several,
    final one => [one],
  };
  return !filters.any(
    (filter) => switch (filter) {
      PdfName(value: 'CCITTFaxDecode' || 'JBIG2Decode') => true,
      _ => false,
    },
  );
}

/// The corners of the unit square after the matrix at [at] in [numbers].
Float32List _corners(Float32List numbers, int at) {
  final a = numbers[at];
  final b = numbers[at + 1];
  final c = numbers[at + 2];
  final d = numbers[at + 3];
  final e = numbers[at + 4];
  final f = numbers[at + 5];
  // All the same way around, so that the ones that overlap add up.
  if (a * d - b * c < 0) {
    return Float32List.fromList(
      [e, f, e + c, f + d, e + a + c, f + b + d, e + a, f + b], //
    );
  }
  return Float32List.fromList(
    [e, f, e + a, f + b, e + a + c, f + b + d, e + c, f + d], //
  );
}

/// About how much of the page can be seen of the picture at [corners].
double _area(
  Float32List corners,
  List<ClipShape> clips,
  double width,
  double height,
) {
  var left = 0.0;
  var top = 0.0;
  var right = width;
  var bottom = height;
  for (final points in [corners, for (final clip in clips) clip.points]) {
    if (points.isEmpty) return 0;
    var (l, t, r, b) = (points[0], points[1], points[0], points[1]);
    for (var i = 2; i + 1 < points.length; i += 2) {
      l = math.min(l, points[i]);
      r = math.max(r, points[i]);
      t = math.min(t, points[i + 1]);
      b = math.max(b, points[i + 1]);
    }
    left = math.max(left, l);
    top = math.max(top, t);
    right = math.min(right, r);
    bottom = math.min(bottom, b);
  }
  return math.max(0, right - left) * math.max(0, bottom - top);
}
