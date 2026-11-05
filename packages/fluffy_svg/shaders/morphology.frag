#version 460 core
// feMorphology as Skia draws it for Chrome: the largest (dilate) or
// smallest (erode) of each channel along one axis, the pixels past the
// input transparent; run once a direction.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// One pixel along the axis.
uniform vec2 uStep;
uniform float uRadius;
// 1 to dilate, -1 to erode.
uniform float uFlip;
uniform sampler2D uInput;

out vec4 fragColor;

vec4 at(vec2 coord) {
  if (coord.x < 0.0 || coord.y < 0.0 || coord.x > uSize.x || coord.y > uSize.y) {
    return vec4(0.0);
  }
  return texture(uInput, coord / uSize);
}

void main() {
  vec2 coord = FlutterFragCoord().xy;
  vec4 aggregate = uFlip * at(coord);
  vec2 delta = uStep;
  for (int i = 1; i <= 256; i++) {
    if (float(i) > uRadius) break;
    aggregate = max(aggregate, max(uFlip * at(coord + delta), uFlip * at(coord - delta)));
    delta += uStep;
  }
  fragColor = uFlip * aggregate;
}
