import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/svg_image.dart';

/// Readies the calling isolate for its first picture (see
/// `FluffySvg.warmUp`): draws a small built-in picture.
void warmUpSvg() {
  final image = parseSvgImage(svgWarmUpSource);
  if (image == null) return;
  final recorder = ui.PictureRecorder();
  image.paint(ui.Canvas(recorder), const ui.Rect.fromLTWH(0, 0, 24, 24));
  recorder.endRecording().dispose();
}

/// The picture [warmUpSvg] draws: what icons, badges and illustrations
/// commonly hold (a sheet, presentation attributes and `style`, paths of
/// every command, shapes, transforms, gradients, clips, `<use>`, strokes)
/// in a few lines; no text, whose fonts a page names itself, and no
/// filters, whose shaders load on their own.
const String svgWarmUpSource =
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" width="24" height="24" '
    'viewBox="0 0 24 24" preserveAspectRatio="xMidYMid meet">'
    '<style>.a{fill:#4285f4;fill-opacity:.9}g>.b{stroke:rgb(0 0 0/50%)}'
    '[data-w]{opacity:.8}</style>'
    '<defs><linearGradient id="l" x2="0" y2="100%" '
    'gradientTransform="rotate(20)"><stop offset="0" stop-color="#bbb" '
    'stop-opacity=".1"/><stop offset="1"/></linearGradient>'
    '<radialGradient id="r" cx="50%" cy="50%" r="50%" '
    'gradientUnits="objectBoundingBox"><stop stop-color="hsl(10 80% 50%)"/>'
    '<stop offset="1" stop-color="transparent"/></radialGradient>'
    '<clipPath id="c"><rect width="24" height="24" rx="3"/></clipPath>'
    '<path id="p" d="M2 2h4v4H2z"/></defs>'
    '<g clip-path="url(#c)" fill="currentColor" fill-rule="evenodd" '
    'transform="translate(.5 .5) scale(1)">'
    '<path class="a" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm0 3c1.7 0 '
    '3 1.3 3 3s-1.3 3-3 3-3-1.3-3-3 1.3-3 3-3zM4 18q4-4 8 0t8 0l-2 2L4 20'
    'c1-1 2-2 3-2s1 1 2 1S10 18 12 18zV12H22v1Z"/>'
    '<rect class="b" x="1" y="1" width="22" height="10" fill="url(#l)" '
    'stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" '
    'stroke-dasharray="2 1"/>'
    '<circle cx="18" cy="6" r="3" fill="url(#r)"/>'
    '<ellipse cx="6" cy="18" rx="3" ry="2" style="fill:red;stroke:none"/>'
    '<line x1="0" y1="23" x2="24" y2="23" stroke="#000" '
    'stroke-miterlimit="4"/>'
    '<polyline points="1,1 3,3 5,1" fill="none" stroke="navy"/>'
    '<polygon points="20,20 23,23 20,23" data-w="1" '
    'transform="rotate(45 21 21) matrix(1 0 0 1 0 0)"/>'
    '<use xlink:href="#p" href="#p" x="16" y="16" opacity=".5"/>'
    '</g></svg>';
