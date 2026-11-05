#version 460 core
// feDisplacementMap as Skia draws it for Chrome (sk_displacement): each
// pixel taken from where the map's channels move it, the nearest one.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uScale;
uniform vec4 uSelectX;
uniform vec4 uSelectY;
uniform sampler2D uInput;
uniform sampler2D uMap;

out vec4 fragColor;

void main() {
  vec2 coord = FlutterFragCoord().xy;
  vec4 map = texture(uMap, coord / uSize);
  vec4 displColor = clamp(vec4(map.rgb / max(map.a, 0.0001), map.a), 0.0, 1.0);
  vec2 displ = vec2(dot(displColor, uSelectX), dot(displColor, uSelectY));
  vec2 from = coord + uScale * (displ - 0.5);
  vec2 pixel = floor(from);
  if (pixel.x < 0.0 || pixel.y < 0.0 || pixel.x >= uSize.x || pixel.y >= uSize.y) {
    fragColor = vec4(0.0);
    return;
  }
  fragColor = texture(uInput, (pixel + 0.5) / uSize);
}
